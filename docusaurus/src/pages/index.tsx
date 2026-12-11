import React from 'react';
import Link from '@docusaurus/Link';
import useBaseUrl from '@docusaurus/useBaseUrl';
import Layout from '@theme/Layout';
import ThemedImage from '@theme/ThemedImage';
import styles from './index.module.css';

const providers = [
  {name: 'Claude Code', color: '#8b5cf6'},
  {name: 'Kiro CLI', color: '#f59e0b'},
  {name: 'Codex', color: '#10b981'},
  {name: 'Kimi CLI', color: '#ec4899'},
  {name: 'Copilot CLI', color: '#3b82f6'},
  {name: 'Cursor CLI', color: '#6366f1'},
  {name: 'OpenCode CLI', color: '#f97316'},
  {name: 'Hermes', color: '#14b8a6'},
  {name: 'Antigravity CLI', color: '#06b6d4'},
];

const features = [
  {
    title: '多智能体编排',
    emoji: '🎯',
    description:
      '用 Handoff、Assign、Send Message 三种模式协调多个 AI 智能体。每个智能体跑在自己独立的 tmux 窗口里。',
    gradient: 'linear-gradient(135deg, #e0f2fe, #bae6fd)',
  },
  {
    title: '不绑定 provider',
    emoji: '🔌',
    description:
      '支持 9 个 provider，包括 Claude Code、Kiro CLI、Codex、Copilot CLI 和 Cursor CLI。同一个会话里可以自由混用。',
    gradient: 'linear-gradient(135deg, #fae8ff, #e9d5ff)',
  },
  {
    title: '原生 MCP',
    emoji: '🔗',
    description:
      '内置 MCP server 把编排能力暴露给任何兼容 MCP 的客户端。拿 museloop 当你的智能体底座。',
    gradient: 'linear-gradient(135deg, #dcfce7, #bbf7d0)',
  },
  {
    title: '定时流程',
    emoji: '⏱️',
    description:
      '定义类 cron 的自动化工作流，按计划跑多智能体流水线。适合 CI/CD 和监控。',
    gradient: 'linear-gradient(135deg, #fef3c7, #fde68a)',
  },
  {
    title: 'Web 面板',
    emoji: '📊',
    description:
      '在浏览器面板里实时监控所有智能体会话，查看输出、派任务、跟踪进度。',
    gradient: 'linear-gradient(135deg, #ede9fe, #ddd6fe)',
  },
  {
    title: '零基础设施',
    emoji: '💻',
    description:
      '完全跑在本机，不依赖云服务。一条命令装好就能开始编排。',
    gradient: 'linear-gradient(135deg, #ccfbf1, #99f6e4)',
  },
];

function HeroSection() {
  return (
    <header className={styles.hero}>
      <div className={styles.heroDecoration}>
        <div className={styles.blob1} />
        <div className={styles.blob2} />
        <div className={styles.blob3} />
      </div>
      <div className={`container ${styles.heroContainer}`}>
        <div className={styles.badge}>开源多智能体框架</div>
        {/* The lockup carries the project name, so the alt text is the
            heading's accessible name rather than a description of the image.
            Two files because the hero background flips to black in dark mode
            and the lockup's navy would disappear against it. */}
        <h1 className={styles.heroLogo}>
          <ThemedImage
            className={styles.heroLockup}
            alt="museloop"
            sources={{
              light: useBaseUrl('/img/museloop-lockup.png'),
              dark: useBaseUrl('/img/museloop-lockup-dark.png'),
            }}
            width={1800}
            height={258}
          />
        </h1>
        <p className={styles.heroTagline}>
          本地优先的 Agent 控制面：把活派给终端里的命令行智能体，收回证据，人只做判断和放行
        </p>
        <div className={styles.heroButtons}>
          <Link className={styles.btnPrimary} to="/docs/intro">
            开始使用 →
          </Link>
          <a
            className={styles.btnSecondary}
            href={useBaseUrl('/course/index.html')}>
            互动课程
          </a>
          <Link
            className={styles.btnSecondary}
            to="https://github.com/musey168/museloop">
            GitHub
          </Link>
        </div>
        <div className={styles.providers}>
          {providers.map((p, i) => (
            <span
              key={i}
              className={styles.providerPill}
              style={{'--pill-color': p.color} as React.CSSProperties}>
              <span className={styles.providerDot} />
              {p.name}
            </span>
          ))}
        </div>
      </div>
    </header>
  );
}

function TerminalSection() {
  return (
    <section className={styles.terminalSection}>
      <div className="container">
        <div className={styles.terminalWrapper}>
          <div className={styles.terminal}>
            <div className={styles.terminalBar}>
              <span className={styles.dot} data-c="red" />
              <span className={styles.dot} data-c="yellow" />
              <span className={styles.dot} data-c="green" />
              <span className={styles.terminalLabel}>museloop — 终端</span>
            </div>
            <pre className={styles.terminalCode}>
<code><span className={styles.prompt}>$</span> <span className={styles.cmd}>museloop launch</span> <span className={styles.flag}>--agents</span> <span className={styles.val}>code_supervisor</span> <span className={styles.flag}>--session-name</span> <span className={styles.val}>main</span>{'\n'}<span className={styles.prompt}>$</span> <span className={styles.cmd}>museloop session send</span> <span className={styles.val}>main</span> <span className={styles.str}>"实现认证模块"</span>{'\n'}<span className={styles.prompt}>$</span> <span className={styles.cmd}>museloop session status</span> <span className={styles.val}>main</span> <span className={styles.flag}>--workers</span>{'\n'}<span className={styles.success}>✓ 3 个终端运行中</span></code>
            </pre>
          </div>
        </div>
      </div>
    </section>
  );
}

function FeaturesSection() {
  return (
    <section className={styles.features}>
      <div className="container">
        <h2 className={styles.sectionHeading}>
          编排 AI 智能体需要的一切
        </h2>
        <p className={styles.sectionSub}>
          一个开箱即用的多智能体协作框架。
        </p>
        <div className={styles.featuresGrid}>
          {features.map((f, i) => (
            <div
              key={i}
              className={styles.featureCard}
              style={{'--card-bg': f.gradient} as React.CSSProperties}>
              <div className={styles.featureEmoji}>{f.emoji}</div>
              <h3 className={styles.featureTitle}>{f.title}</h3>
              <p className={styles.featureDesc}>{f.description}</p>
            </div>
          ))}
        </div>
      </div>
    </section>
  );
}

export default function Home(): React.JSX.Element {
  return (
    <Layout description="面向多智能体 AI 工作流的轻量编排">
      <HeroSection />
      <TerminalSection />
      <main>
        <FeaturesSection />
      </main>
    </Layout>
  );
}
