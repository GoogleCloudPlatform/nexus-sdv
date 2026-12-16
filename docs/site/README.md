# Nexus SDV Documentation

The source of [docs.nexus-sdv.io](https://docs.nexus-sdv.io), built with Astro Starlight.

## 🚀 Project Structure

Inside the project, you'll see the following folders and files:

```
.
├── public/
├── src/
│   ├── assets/
│   ├── components/
│   ├── content/
│   │   └── docs/
│   ├── styles/
│   └── content.config.ts
├── astro.config.mjs
├── firebase.json
├── package.json
└── tsconfig.json
```

## How to create pages

### Add new markdown files to the docs directory
Add more pages by creating new `.md` or `.mdx` files in the `src/content/docs/` directory.
Each file is exposed as a route based on its file name.

### Content of Markdown files
Each Markdown file can include frontmatter at the top of the file to set metadata like the page title and description.
The title is used in the sidebar and the browser tab, while the description is used in the meta-description tag for SEO.

For example, to change the title of the page `example.md`, edit the `title` field below:

```md
---
title: Nexus SDV Documentation
description: Get started building your docs site.
---

This is the content of the Nexus SDV Documentation page.
```

## How to create sections and organize the sidebar
The sidebar navigation is defined in the `astro.config.mjs` file.
You can create sections and organize pages by modifying the `sidebar` array in this file.
Each section can have a `label` (headline) and an array of `items`, which can be either links to pages or nested sections.

## Adding images and static assets
Images can be added to `src/assets/` and embedded in Markdown with a relative link.

Static assets, like favicons, can be placed in the `public/` directory.

## Commands

Run all commands from `docs/site/`:

| Command                   | Action                                           |
| :------------------------ | :----------------------------------------------- |
| `npm install`             | Installs dependencies                            |
| `npm run dev`             | Starts local dev server at `localhost:4321`      |
| `npm run build`           | Build your production site to `./dist/`          |
| `npm run preview`         | Preview your build locally, before deploying     |
| `npm run astro ...`       | Run CLI commands like `astro add`, `astro check` |
| `npm run astro -- --help` | Get help using the Astro CLI                     |

## How to deploy to production docs.nexus-sdv.io

The workflow `.github/workflows/astro.yml` publishes the site to GitHub Pages. It runs only when started by hand.

The public site is deployed with Firebase Hosting (`firebase.json`, `.firebaserc`):

```bash
npm install -g firebase-tools
firebase login --reauth
npm run build
firebase deploy
```


## Want to learn more?

Check out [Starlight’s docs](https://starlight.astro.build/), read [the Astro documentation](https://docs.astro.build), or jump into the [Astro Discord server](https://astro.build/chat).
