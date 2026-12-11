/**
 * museloop 标记：一只小恐龙，尾巴卷成一个环。
 *
 * 内联而不是当资源加载，理由有两个：32px 下这个图标比一次 HTTP 请求还小；
 * 打包进 Python wheel 的只有构建产物（`src/museloop/web_ui/**`），
 * 图标不进资源管线，就少一个可能丢的文件。
 *
 * 这里用的是深色面的颜色（docusaurus/static/img/museloop-mark-dark.svg）：
 * 控制台顶栏永远是深色，浅色版的翡翠 600 在那个底上对比度不够。
 *
 * 几何的标准在 docusaurus/static/img/museloop-mark.svg。有三份文件带着同一套
 * 坐标，各自带一套颜色：那份、它的深色版、还有这个组件。改形状要三处一起改。
 */
export function MuseloopMark({ size = 32 }: { size?: number }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 120 120"
      role="img"
      aria-label="museloop"
    >
      <g transform="translate(5 0)">
        <path
          d="M46 72C30 76 16 84 17 96c1 12 16 16 24 9"
          fill="none"
          stroke="#34D399"
          strokeWidth="13"
          strokeLinecap="round"
        />
        <ellipse cx="52" cy="68" rx="15" ry="13" fill="#34D399" />
        <path
          d="M38.85 26.65 L28.09 26.05 L35.46 33.91 Z"
          fill="#34D399"
          stroke="#34D399"
          strokeWidth="4"
          strokeLinejoin="round"
        />
        <path
          d="M45.58 20.23 L37.26 16.96 L39.64 25.58 Z"
          fill="#34D399"
          stroke="#34D399"
          strokeWidth="4"
          strokeLinejoin="round"
        />
        <path
          d="M54.29 16.95 L48.56 12.58 L46.73 19.56 Z"
          fill="#34D399"
          stroke="#34D399"
          strokeWidth="4"
          strokeLinejoin="round"
        />
        <circle cx="58" cy="40" r="23" fill="#34D399" />
        <ellipse cx="84" cy="52" rx="16" ry="13" fill="#34D399" />
        <circle cx="66" cy="32" r="8.5" fill="#FFFFFF" />
        <circle cx="68" cy="34" r="4.2" fill="#0F172A" />
        <circle cx="93" cy="48" r="2.4" fill="#0F172A" opacity="0.55" />
        <path
          d="M78 56 Q87 63 96 54"
          fill="none"
          stroke="#0F172A"
          strokeWidth="2.6"
          strokeLinecap="round"
          opacity="0.55"
        />
      </g>
    </svg>
  );
}
