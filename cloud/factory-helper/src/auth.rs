// Copyright (c) 2026 Valtech Mobility, All Rights Reserved.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//         http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

use crate::error::AppError;
use jsonwebtoken::{decode, decode_header, Algorithm, DecodingKey, Validation};
use serde::Deserialize;
use std::{collections::HashMap, future::Future, pin::Pin};
use tokio::sync::RwLock;

pub const REQUIRED_ROLE: &str = "factory-operator";

#[derive(Debug, Deserialize)]
pub struct RealmAccess {
    pub roles: Vec<String>,
}

#[derive(Debug, Deserialize)]
pub struct Claims {
    pub exp: u64,
    pub iss: String,
    pub realm_access: Option<RealmAccess>,
}

pub fn has_factory_operator_role(claims: &Claims) -> bool {
    claims
        .realm_access
        .as_ref()
        .map_or(false, |r| r.roles.iter().any(|x| x == REQUIRED_ROLE))
}

pub trait TokenVerifier: Send + Sync {
    fn verify<'a>(
        &'a self,
        bearer: &'a str,
    ) -> Pin<Box<dyn Future<Output = Result<Claims, AppError>> + Send + 'a>>;
}

#[derive(Deserialize)]
struct Jwk {
    kid: String,
    n: String,
    e: String,
    kty: String,
}
#[derive(Deserialize)]
struct Jwks {
    keys: Vec<Jwk>,
}

pub struct KeycloakVerifier {
    issuer: String,
    keys: RwLock<HashMap<String, DecodingKey>>,
    http: reqwest::Client,
}

impl KeycloakVerifier {
    /// `extra_ca_pem`: optional PEM trust anchor for the JWKS fetch — Keycloak's
    /// TLS cert is issued by Nexus's own server CA, not a public root.
    pub fn new(issuer: String, extra_ca_pem: Option<Vec<u8>>) -> Self {
        let mut builder = reqwest::Client::builder();
        if let Some(pem) = extra_ca_pem {
            for cert in reqwest::Certificate::from_pem_bundle(&pem).unwrap_or_default() {
                builder = builder.add_root_certificate(cert);
            }
        }
        Self {
            issuer,
            keys: RwLock::new(HashMap::new()),
            http: builder.build().expect("reqwest client"),
        }
    }

    async fn refresh_jwks(&self) -> Result<(), AppError> {
        let url = format!("{}/protocol/openid-connect/certs", self.issuer);
        let jwks: Jwks = self
            .http
            .get(&url)
            .send()
            .await
            .map_err(|_| AppError::Unauthorized)?
            .json()
            .await
            .map_err(|_| AppError::Unauthorized)?;
        let mut map = self.keys.write().await;
        map.clear();
        for k in jwks.keys.into_iter().filter(|k| k.kty == "RSA") {
            if let Ok(dk) = DecodingKey::from_rsa_components(&k.n, &k.e) {
                map.insert(k.kid, dk);
            }
        }
        Ok(())
    }
}

impl TokenVerifier for KeycloakVerifier {
    fn verify<'a>(
        &'a self,
        bearer: &'a str,
    ) -> Pin<Box<dyn Future<Output = Result<Claims, AppError>> + Send + 'a>> {
        Box::pin(async move {
            let header = decode_header(bearer).map_err(|_| AppError::Unauthorized)?;
            let kid = header.kid.ok_or(AppError::Unauthorized)?;
            if !self.keys.read().await.contains_key(&kid) {
                self.refresh_jwks().await?; // unknown kid: refresh once (rotation)
            }
            let keys = self.keys.read().await;
            let key = keys.get(&kid).ok_or(AppError::Unauthorized)?;
            let mut validation = Validation::new(Algorithm::RS256);
            validation.set_issuer(&[&self.issuer]);
            validation.validate_aud = false; // Keycloak client_credentials tokens: aud varies by mapper config
            let data = decode::<Claims>(bearer, key, &validation).map_err(|_| AppError::Unauthorized)?;
            Ok(data.claims)
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn role_present_passes_absent_fails() {
        let with = Claims {
            exp: 0,
            iss: String::new(),
            realm_access: Some(RealmAccess {
                roles: vec!["x".into(), "factory-operator".into()],
            }),
        };
        let without = Claims {
            exp: 0,
            iss: String::new(),
            realm_access: Some(RealmAccess { roles: vec!["other".into()] }),
        };
        let none = Claims { exp: 0, iss: String::new(), realm_access: None };
        assert!(has_factory_operator_role(&with));
        assert!(!has_factory_operator_role(&without));
        assert!(!has_factory_operator_role(&none));
    }

    // The signature and claim checks of verify(), with a key generated for the test.
    mod verify {
        use super::super::*;
        use aws_lc_rs::encoding::AsDer;
        use aws_lc_rs::rsa::{KeyPair, KeySize, PublicKeyComponents};
        use aws_lc_rs::signature::KeyPair as _;
        use jsonwebtoken::{encode, EncodingKey, Header};
        use serde_json::json;

        const ISSUER: &str = "https://keycloak.test/realms/nexus";

        fn setup() -> (KeycloakVerifier, EncodingKey) {
            let kp = KeyPair::generate(KeySize::Rsa2048).unwrap();
            let public = PublicKeyComponents::<Vec<u8>>::from(kp.public_key());
            let verifier = KeycloakVerifier::new(ISSUER.into(), None);
            verifier.keys.try_write().unwrap().insert(
                "k1".into(),
                DecodingKey::from_rsa_raw_components(&public.n, &public.e),
            );
            let der = AsDer::<aws_lc_rs::encoding::Pkcs8V1Der>::as_der(&kp).unwrap();
            let pem = format!(
                "-----BEGIN PRIVATE KEY-----\n{}\n-----END PRIVATE KEY-----\n",
                base64::Engine::encode(&base64::engine::general_purpose::STANDARD, der.as_ref())
            );
            (verifier, EncodingKey::from_rsa_pem(pem.as_bytes()).unwrap())
        }

        fn token(key: &EncodingKey, claims: serde_json::Value) -> String {
            let mut header = Header::new(Algorithm::RS256);
            header.kid = Some("k1".into());
            encode(&header, &claims, key).unwrap()
        }

        fn in_one_hour() -> u64 {
            jsonwebtoken::get_current_timestamp() + 3600
        }

        #[tokio::test]
        async fn a_valid_token_is_accepted() {
            let (v, key) = setup();
            let t = token(
                &key,
                json!({"exp": in_one_hour(), "iss": ISSUER,
                "realm_access": {"roles": ["factory-operator"]}}),
            );
            let claims = v.verify(&t).await.expect("valid token");
            assert!(has_factory_operator_role(&claims));
        }

        #[tokio::test]
        async fn a_wrong_issuer_is_rejected() {
            let (v, key) = setup();
            let t = token(&key, json!({"exp": in_one_hour(), "iss": "https://other"}));
            assert!(v.verify(&t).await.is_err());
        }

        #[tokio::test]
        async fn an_expired_token_is_rejected() {
            let (v, key) = setup();
            let t = token(&key, json!({"exp": 1, "iss": ISSUER}));
            assert!(v.verify(&t).await.is_err());
        }

        #[tokio::test]
        async fn an_expiry_that_is_not_a_number_is_rejected() {
            let (v, key) = setup();
            let t = token(&key, json!({"exp": "9999999999", "iss": ISSUER}));
            assert!(v.verify(&t).await.is_err());
        }

        #[tokio::test]
        async fn a_token_signed_with_another_key_is_rejected() {
            let (v, _) = setup();
            let (_, other) = setup();
            let t = token(&other, json!({"exp": in_one_hour(), "iss": ISSUER}));
            assert!(v.verify(&t).await.is_err());
        }
    }
}
