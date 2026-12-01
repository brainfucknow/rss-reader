from collections.abc import Callable
from typing import Any

from sqlalchemy.engine import Dialect
from sqlalchemy.types import UserDefinedType


class Xid8(UserDefinedType[int]):
    """PostgreSQL's 64-bit transaction ID. Compared in SQL via pg_visible_in_snapshot."""

    cache_ok = True

    def get_col_spec(self, **kw: Any) -> str:
        return "xid8"

    def result_processor(
        self, dialect: Dialect, coltype: object
    ) -> Callable[[Any], int | None]:
        def process(value: Any) -> int | None:
            return None if value is None else int(value)

        return process
