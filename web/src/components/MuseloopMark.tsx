/**
 * museloop 标记：一条环带，扣成两瓣。
 *
 * 几何是双纽线按法线偏移得到的环带，两瓣在中间交叠过一次——交叠处就是
 * 「任务绕一圈回到起点」这件事本身。整条带子没有一处直线拐角，所以缩到
 * 16px 也不会出现毛刺。
 *
 * 内联而不是当资源加载：32px 下这个图标比一次 HTTP 请求还小；打包进
 * Python wheel 的只有构建产物（`src/museloop/web_ui/**`），图标不进资源
 * 管线，就少一个可能丢的文件。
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
      viewBox="24 41 80 46"
      role="img"
      aria-label="museloop"
    >
      <path d="{d}" fill="#34D399" />
    </svg>
  );
}
