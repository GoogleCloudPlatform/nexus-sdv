/**
 * Copyright (c) 2026 Valtech Mobility, All Rights Reserved.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *         http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import type { NextAuthOptions } from 'next-auth';
import KeycloakProvider from 'next-auth/providers/keycloak';

// Extend NextAuth types so session.groups is available project-wide.
declare module 'next-auth' {
  interface Session {
    groups: string[];
    roles: string[];
  }
}
declare module 'next-auth/jwt' {
  interface JWT {
    groups?: string[];
    roles?: string[];
  }
}

/** Realm role that sees every vehicle identity, not just its own group's. */
export const ADMIN_ROLE = 'nexus-admin';

export const authOptions: NextAuthOptions = {
  providers: [
    KeycloakProvider({
      clientId: process.env.KEYCLOAK_CLIENT_ID!,
      clientSecret: process.env.KEYCLOAK_CLIENT_SECRET!,
      issuer: process.env.KEYCLOAK_ISSUER!,
    }),
  ],
  pages: {
    signIn: '/auth/signin',
  },
  callbacks: {
    jwt({ token, profile }) {
      // profile is only present on first sign-in; persist groups into JWT.
      if (profile) {
        const p = profile as { groups?: string[]; realm_access?: { roles?: string[] } };
        token.groups = p.groups ?? [];
        // Realm roles reach the ID token through a dedicated protocol mapper —
        // Keycloak puts them in the access token by default, not here. The mapper
        // is created by keycloak-provision-fleet-user.sh.
        token.roles = p.realm_access?.roles ?? [];
      }
      return token;
    },
    session({ session, token }) {
      session.groups = token.groups ?? [];
      session.roles = token.roles ?? [];
      return session;
    },
  },
};
