"""Idempotent storage for feeds, subscriptions and per-reader articles.

Functions never commit: the caller owns the transaction. Spec:
docs/factory/specs/FQ-28/03-design.md.

FQ-28 S0 stand-ins, replaced in later slices: URL normalisation is strip() only
(S1), ingest does not de-duplicate within a batch (S2), and lock_feed is a no-op (S3).
"""

import hashlib
import uuid
from collections.abc import Sequence
from dataclasses import dataclass
from datetime import datetime
from typing import Any, Literal

from sqlalchemy import and_, literal_column
from sqlalchemy.dialects.postgresql import insert
from sqlmodel import Session, col, select, update
from sqlmodel.sql.expression import SelectOfScalar

from app.models import Article, Feed, Subscription

ArticleScope = Literal["followed", "saved"]


@dataclass(frozen=True)
class IngestEntry:
    entry_key: str
    title: str | None = None
    url: str | None = None
    author: str | None = None
    summary: str | None = None
    content: str | None = None
    published_at: datetime | None = None


def entry_key_hash(entry_key: str) -> str:
    return hashlib.sha256(entry_key.encode("utf-8")).hexdigest()


def lock_feed(session: Session, feed_id: uuid.UUID) -> None:  # noqa: ARG001
    """Stand-in until S3, which takes pg_advisory_xact_lock for the feed."""


def get_or_create_feed(session: Session, *, url: str) -> Feed:
    values = insert(Feed).values(id=uuid.uuid4(), url=url.strip())
    stmt = values.on_conflict_do_update(
        index_elements=["url"], set_={"url": values.excluded.url}
    ).returning(Feed)
    feed = session.scalars(stmt).one()
    assert isinstance(feed, Feed)
    return feed


def subscribe(
    session: Session, *, user_id: uuid.UUID, feed_id: uuid.UUID
) -> tuple[Subscription, bool]:
    lock_feed(session, feed_id)
    values = insert(Subscription).values(
        id=uuid.uuid4(), user_id=user_id, feed_id=feed_id
    )
    subscription, created = session.execute(
        values.on_conflict_do_update(
            index_elements=["user_id", "feed_id"],
            set_={"user_id": values.excluded.user_id},
        ).returning(Subscription, literal_column("xmax = 0").label("created"))
    ).one()
    assert isinstance(subscription, Subscription)
    return subscription, bool(created)


def ingest(
    session: Session,
    *,
    feed_id: uuid.UUID,
    entries: Sequence[IngestEntry],
    only_user_id: uuid.UUID | None = None,
) -> list[Article]:
    """Insert each entry for each current subscriber; return only the new rows."""
    lock_feed(session, feed_id)
    subscribers = select(Subscription.user_id).where(Subscription.feed_id == feed_id)
    if only_user_id is not None:
        subscribers = subscribers.where(Subscription.user_id == only_user_id)
    user_ids = session.exec(subscribers).all()

    rows: list[dict[str, Any]] = [
        {
            "id": uuid.uuid4(),
            "user_id": user_id,
            "feed_id": feed_id,
            "entry_key": entry.entry_key,
            "entry_key_hash": entry_key_hash(entry.entry_key),
            "title": entry.title,
            "url": entry.url,
            "author": entry.author,
            "summary": entry.summary,
            "content": entry.content,
            "published_at": entry.published_at,
        }
        for user_id in user_ids
        for entry in entries
    ]
    if not rows:
        return []
    stmt = (
        insert(Article)
        .values(rows)
        .on_conflict_do_nothing(index_elements=["user_id", "feed_id", "entry_key_hash"])
        .returning(Article)
    )
    return list(session.scalars(stmt).all())


def set_article_state(
    session: Session,
    *,
    user_id: uuid.UUID,
    article_id: uuid.UUID,
    read: bool | None = None,
    saved: bool | None = None,
) -> Article | None:
    changes = {k: v for k, v in {"read": read, "saved": saved}.items() if v is not None}
    owned = and_(col(Article.id) == article_id, col(Article.user_id) == user_id)
    if not changes:
        return session.exec(select(Article).where(owned)).one_or_none()
    stmt = update(Article).where(owned).values(**changes).returning(Article)
    article = session.scalars(stmt).one_or_none()
    assert article is None or isinstance(article, Article)
    return article


def visible_articles(
    *, user_id: uuid.UUID, scope: ArticleScope
) -> SelectOfScalar[Article]:
    """The one scope rule every article list reuses. No ordering or paging."""
    if scope == "followed":
        return (
            select(Article)
            .join(
                Subscription,
                and_(
                    col(Subscription.feed_id) == col(Article.feed_id),
                    col(Subscription.user_id) == col(Article.user_id),
                ),
            )
            .where(Article.user_id == user_id)
        )
    raise NotImplementedError("scope 'saved' arrives in FQ-28 S2")
