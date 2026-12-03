package repo

import (
	"gorm.io/gorm"
	"museloop/internal/domain"
)

func (r *ProjectsRepo) projectInTx(tx *gorm.DB, id string) (domain.Project, bool) {
	return payloadOne[domain.Project](tx, "projects", id)
}
