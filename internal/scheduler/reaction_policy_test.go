package scheduler

import "testing"

// 按类型开关反应：code 全开；research/ops 只保留标签派单，
// CI、评审（review_comments/bot_review）、合并冲突默认关（ADR 0020）。
func TestReactionEnabledByWorkType(t *testing.T) {
	blocked := []ReactionKind{
		ReactionCIFailure, ReactionReviewComments, ReactionBotReview, ReactionMergeConflicts,
	}

	for _, wt := range []string{"", "code"} {
		for _, k := range allReactionKinds {
			if !reactionEnabled(wt, k) {
				t.Errorf("交付类型 %q 的反应 %q 应默认开启", wt, k)
			}
		}
	}

	for _, wt := range []string{"research", "ops"} {
		if !reactionEnabled(wt, ReactionLabelCommand) {
			t.Errorf("交付类型 %q 应保留标签派单反应", wt)
		}
		for _, k := range blocked {
			if reactionEnabled(wt, k) {
				t.Errorf("交付类型 %q 的反应 %q 应默认关闭", wt, k)
			}
		}
		got := enabledReactions(wt)
		if len(got) != 1 || got[0] != string(ReactionLabelCommand) {
			t.Errorf("交付类型 %q 默认反应应只剩 label_commands，得到 %v", wt, got)
		}
	}

	if n := len(enabledReactions("code")); n != len(allReactionKinds) {
		t.Errorf("code 应开启全部 %d 类反应，得到 %d", len(allReactionKinds), n)
	}
}
