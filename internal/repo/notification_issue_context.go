package repo

import (
	"gorm.io/gorm"
	"museloop/internal/domain"
)

func (r *IssuesRepo) issueInTx(tx *gorm.DB, id string) (domain.Issue, bool) {
	return payloadOne[domain.Issue](tx, "issues", id)
}
