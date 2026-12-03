package repo

import (
	"fmt"
	mysqldriver "github.com/go-sql-driver/mysql"
	"testing"
)

// Only "this server cannot run the projection" disables it for the process;
// a transient failure (lock wait, lost connection) keeps trying next time.
func TestSummaryProjectionUnsupportedOnlyForMissingJSONTable(t *testing.T) {
	for _, number := range []uint16{1064, 1305} {
		if !summaryProjectionUnsupported(fmt.Errorf("list: %w", &mysqldriver.MySQLError{Number: number})) {
			t.Fatalf("error %d must disable the projection", number)
		}
	}
	for _, err := range []error{&mysqldriver.MySQLError{Number: 1205}, fmt.Errorf("driver: bad connection"), nil} {
		if summaryProjectionUnsupported(err) {
			t.Fatalf("%v must not disable the projection", err)
		}
	}
}
