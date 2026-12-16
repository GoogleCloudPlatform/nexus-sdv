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

// @ts-check
import { defineConfig } from "astro/config";
import starlight from "@astrojs/starlight";

// https://astro.build/config
export default defineConfig({
  integrations: [
    starlight({
      title: "Nexus SDV",
      logo: {
        src: "./src/assets/brand/logo.png",
        alt: "Nexus SDV Logo",
      },
      customCss: [
        './src/styles/custom.css', // Hier muss der Pfad exakt stimmen!
      ],
      social: [
        {
          icon: "github",
          label: "GitHub",
          href: "https://github.com/GoogleCloudPlatform/nexus-sdv",
        },
      ],
      sidebar: [
        {
          label: "Getting Started",
          items: [
            // Each item here is one entry in the navigation menu.
            { label: "Deployment", slug: "getting-started/deployment" },
            { label: "Cloud-native Deployment", slug: "getting-started/cloud-native-deployment" },
            { label: "Clients", slug: "getting-started/clients" },
            { label: "Factory Helper", slug: "getting-started/factory-helper" },
            { label: "FleetView", slug: "getting-started/fleetview" },
            { label: "Operating", slug: "getting-started/operating" },
            { label: "Agent Skills", slug: "getting-started/agent-skills" },
            { label: "Teardown", slug: "getting-started/teardown" },
          ],
        },
				{

					label: "Core Concepts",
					items: [
            // Each item here is one entry in the navigation menu.
            { label: "Architecture", slug: "core-concepts/architecture" },
            { label: "Security", slug: "core-concepts/security" },
            { label: "Telemetry", slug: "core-concepts/telemetry" },
            { label: "Vehicle Registry", slug: "core-concepts/vehicle-registry" },
            { label: "Inventory", slug: "core-concepts/inventory" },
          ],
				},
      ],
    }),
  ],
});
