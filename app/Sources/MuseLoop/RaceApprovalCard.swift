import SwiftUI
import MuseLoopKit

/// 审批卡（lead-2 §③6/7）：不是二元的「允许 / 拒绝」，而是三个选项——
/// 允许、拒绝、以后都允许这条；并且写清这次授权的**作用域与时效**。
///
/// 数据来自 cao-server 的真 plan（`CAOPlanApprovalClient.fetchPlan`）。
/// 没有真 plan 就不渲染这张卡，不 mock。
struct RaceApprovalCard: View {
    /// 真 plan（来自 cao-server）。
    let plan: CAOWorkflowPlan
    /// 主题 token。
    let theme: RaceTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 标题行：状态徽章 + 标题
            HStack(spacing: RaceTheme.Space.s2) {
                Circle().fill(theme.blue).frame(width: 8, height: 8)
                Text("等你处理")
                    .font(.system(size: 12))
                    .foregroundColor(theme.muted)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .overlay(RoundedRectangle(cornerRadius: RaceTheme.Radius.badge).stroke(theme.border, lineWidth: 1))
                Spacer()
                Text("作用域与时效")
                    .font(.system(size: 12))
                    .foregroundColor(theme.muted)
            }
            .padding(.horizontal, RaceTheme.Space.s4)
            .padding(.top, RaceTheme.Space.s4)

            Text("允许这一步吗")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(theme.text)
                .padding(.horizontal, RaceTheme.Space.s4)
                .padding(.top, RaceTheme.Space.s2)

            Text("这次授权只覆盖当前会话；选「以后都允许这条」才会记住到本项目。")
                .font(.system(size: 13))
                .foregroundColor(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, RaceTheme.Space.s4)
                .padding(.top, RaceTheme.Space.s1)

            VStack(alignment: .leading, spacing: RaceTheme.Space.s1) {
                field("plan", plan.planID ?? "—")
                field("run", plan.runID)
                field("层级", plan.tier)
            }
            .padding(.horizontal, RaceTheme.Space.s4)
            .padding(.top, RaceTheme.Space.s3)

            Divider().overlay(theme.border)
                .padding(.top, RaceTheme.Space.s4)

            // 三选项：允许 / 拒绝 / 以后都允许这条。
            HStack(spacing: RaceTheme.Space.s2) {
                Text("允许")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(theme.bg)
                    .padding(.horizontal, RaceTheme.Space.s4)
                    .frame(height: RaceTheme.Size.form)
                    .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).fill(theme.accent))
                Text("拒绝")
                    .font(.system(size: 13))
                    .foregroundColor(theme.text)
                    .padding(.horizontal, RaceTheme.Space.s4)
                    .frame(height: RaceTheme.Size.form)
                    .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).fill(Color.clear))
                    .overlay(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).stroke(theme.border, lineWidth: 1))
                Text("以后都允许这条")
                    .font(.system(size: 13))
                    .foregroundColor(theme.text)
                    .padding(.horizontal, RaceTheme.Space.s4)
                    .frame(height: RaceTheme.Size.form)
                    .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).fill(Color.clear))
                    .overlay(RoundedRectangle(cornerRadius: RaceTheme.Radius.control).stroke(theme.border, lineWidth: 1))
                Spacer()
            }
            .padding(RaceTheme.Space.s4)
        }
        .frame(width: 520)
        .background(RoundedRectangle(cornerRadius: RaceTheme.Radius.card).fill(theme.panel))
        .overlay(RoundedRectangle(cornerRadius: RaceTheme.Radius.card).stroke(theme.border, lineWidth: 1))
    }

    /// 一个键值行：键用次级字，值用等宽（ID 类信息）。
    private func field(_ key: String, _ value: String) -> some View {
        HStack(spacing: RaceTheme.Space.s2) {
            Text(key)
                .font(.system(size: 12))
                .foregroundColor(theme.muted)
                .frame(width: 48, alignment: .leading)
            Text(value)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(theme.text)
                .lineLimit(1)
            Spacer()
        }
    }
}
