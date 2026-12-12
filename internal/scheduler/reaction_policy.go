// 反应机制本体归阶段二 #58。本文件只留「按交付类型开关反应」的判定接缝：
// 派工/演练时据工单交付类型判定哪些反应默认启用，默认规则见 ADR 0020「默认反应」列。
// 真正轮询外部事实、触发续跑的实现在 #58，这里不引任何反应逻辑。
package scheduler

// ReactionKind 是一类反馈反应的标识，取值与规格-架构「反馈回灌时序」一致。
type ReactionKind string

const (
	ReactionLabelCommand    ReactionKind = "label_commands"
	ReactionCIFailure       ReactionKind = "ci_failure"
	ReactionReviewComments  ReactionKind = "review_comments"
	ReactionBotReview       ReactionKind = "bot_review"
	ReactionMergeConflicts  ReactionKind = "merge_conflicts"
	ReactionAutoMerge       ReactionKind = "auto_merge"
	ReactionMergeCompletion ReactionKind = "merge_completion"
)

// allReactionKinds 是全部反应类别，顺序固定，供演练计划稳定展示。
var allReactionKinds = []ReactionKind{
	ReactionLabelCommand, ReactionCIFailure, ReactionReviewComments, ReactionBotReview,
	ReactionMergeConflicts, ReactionAutoMerge, ReactionMergeCompletion,
}

// reactionEnabled 判定某交付类型默认是否开启某类反应（ADR 0020）：
// code 七类全开；research / ops 只保留标签派单，其余外部事实反应默认关，
// 避免调研/事务票被 CI 失败、评审评论、合并冲突反复拉起。
func reactionEnabled(workType string, kind ReactionKind) bool {
	switch workType {
	case "", "code":
		return true
	default:
		return kind == ReactionLabelCommand
	}
}

// enabledReactions 返回某交付类型默认开启的反应类别列表（供演练计划展示）。
func enabledReactions(workType string) []string {
	out := make([]string, 0, len(allReactionKinds))
	for _, k := range allReactionKinds {
		if reactionEnabled(workType, k) {
			out = append(out, string(k))
		}
	}
	return out
}
