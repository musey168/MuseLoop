import type {SidebarsConfig} from '@docusaurus/plugin-content-docs';

const sidebars: SidebarsConfig = {
  docsSidebar: [
    'intro',
    {
      type: 'category',
      label: '开始使用',
      items: ['getting-started/installation', 'getting-started/quick-start'],
    },
    {
      type: 'category',
      label: '核心概念',
      items: [
        'core-concepts/architecture',
        'core-concepts/sessions',
        'core-concepts/orchestration-patterns',
      ],
    },
    {
      type: 'category',
      label: '编排模式',
      items: [
        'patterns/handoff',
        'patterns/assign',
        'patterns/send-message',
      ],
    },
    {
      type: 'category',
      label: '功能',
      items: [
        'features/multi-provider',
        'features/mcp-server',
        'features/profiles',
        'features/scheduled-flows',
        'features/web-ui',
        'features/herdr-app',
      ],
    },
    {
      type: 'category',
      label: '指南',
      items: [
        'guides/building-with-claude-code',
        'guides/building-with-kiro',
        'guides/remote-museloop',
      ],
    },
    {
      type: 'category',
      label: '参考',
      items: [
        'reference/cli-commands',
        'reference/configuration',
        'reference/environment-variables',
      ],
    },
  ],
};

export default sidebars;
