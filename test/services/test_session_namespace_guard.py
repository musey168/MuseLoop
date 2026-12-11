"""session_service.delete_session only ever tears down museloop- sessions."""

from unittest.mock import patch

import pytest

from museloop.services.session_service import delete_session


def test_delete_session_refuses_unprefixed_name_before_touching_anything():
    with (
        patch("museloop.services.session_service.list_terminals_by_session") as rows,
        patch("museloop.services.session_service.get_backend") as backend,
    ):
        with pytest.raises(ValueError, match="not a MUSELOOP session name"):
            delete_session("dev")
    rows.assert_not_called()
    backend.assert_not_called()
