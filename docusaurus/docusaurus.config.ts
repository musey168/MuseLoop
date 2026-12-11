import {themes as prismThemes} from 'prism-react-renderer';
import type {Config} from '@docusaurus/types';
import type * as Preset from '@docusaurus/preset-classic';
// Records the npm packages in the client bundle, for the shipped-only dependency gate (#1398).
import {docusaurusClientPackagesPlugin} from '../scripts/shipped-packages.mjs';

const config: Config = {
  title: 'museloop',
  tagline: '本地优先的 Agent 控制面',
  favicon: 'img/favicon.ico',

  future: {
    v4: true,
  },

  url: 'https://musey168.github.io',
  baseUrl: '/museloop/',

  organizationName: 'musey168',
  projectName: 'museloop',

  onBrokenLinks: 'throw',

  markdown: {
    hooks: {
      onBrokenMarkdownLinks: 'warn',
    },
  },

  i18n: {
    defaultLocale: 'zh-Hans',
    locales: ['zh-Hans'],
  },

  plugins: [docusaurusClientPackagesPlugin],

  presets: [
    [
      'classic',
      {
        docs: {
          sidebarPath: './sidebars.ts',
          editUrl:
            'https://github.com/musey168/museloop/tree/main/docusaurus/',
        },
        blog: {
          blogTitle: 'museloop 博客',
          blogDescription:
            '关于 museloop 的教程、深度解析与实践故事。',
          blogSidebarTitle: '最近文章',
          blogSidebarCount: 'ALL',
          postsPerPage: 10,
          showReadingTime: true,
          editUrl:
            'https://github.com/musey168/museloop/tree/main/docusaurus/',
          feedOptions: {
            type: ['rss', 'atom'],
            title: 'museloop 博客',
            description:
              '关于 museloop 的教程、深度解析与实践故事。',
            xslt: true,
          },
          // Contributors must register in blog/authors.yml and pick a tag from
          // blog/tags.yml, so both go through PR review instead of accumulating
          // one-off values. A missing truncate marker dumps a whole post onto
          // the list page, so that fails the build too. See CONTRIBUTING.md.
          onInlineAuthors: 'throw',
          onInlineTags: 'throw',
          onUntruncatedBlogPosts: 'throw',
        },
        theme: {
          customCss: './src/css/custom.css',
        },
      } satisfies Preset.Options,
    ],
  ],

  themeConfig: {
    // Default preview image for link unfurls (og:image / twitter:image).
    // Individual pages can override it with `image:` in their front matter.
    image: 'img/museloop-social-card.png',
    colorMode: {
      respectPrefersColorScheme: true,
    },
    navbar: {
      title: 'museloop',
      // srcDark is not optional here: dark mode paints the navbar pure black
      // (see the navbar background override in src/css/custom.css), and the
      // mark's navy contrasts against that at only ~2:1. The dark file lifts
      // navy to a light tint; everything else about the two is identical.
      logo: {
        alt: '',
        src: 'img/museloop-mark.svg',
        srcDark: 'img/museloop-mark-dark.svg',
        width: 32,
        height: 32,
      },
      items: [
        {
          type: 'docSidebar',
          sidebarId: 'docsSidebar',
          position: 'left',
          label: '文档',
        },
        {
          href: 'pathname:///course/index.html',
          label: '互动课程',
          position: 'left',
        },
        {
          to: '/blog',
          label: '博客',
          position: 'left',
        },
        {
          href: 'https://github.com/musey168/museloop',
          label: 'GitHub',
          position: 'right',
        },
      ],
    },
    footer: {
      style: 'dark',
      links: [
        {
          title: '文档',
          items: [
            {
              label: '开始使用',
              to: '/docs/intro',
            },
            {
              label: '互动课程',
              href: 'pathname:///course/index.html',
            },
          ],
        },
        {
          title: '社区',
          items: [
            {
              label: '博客',
              to: '/blog',
            },
            {
              label: 'GitHub 讨论',
              href: 'https://github.com/musey168/museloop/discussions',
            },
            {
              label: 'GitHub Issue',
              href: 'https://github.com/musey168/museloop/issues',
            },
          ],
        },
      ],
    },
    prism: {
      theme: prismThemes.github,
      darkTheme: prismThemes.dracula,
      additionalLanguages: ['bash', 'python', 'yaml', 'json', 'toml'],
    },
  } satisfies Preset.ThemeConfig,
};

export default config;
