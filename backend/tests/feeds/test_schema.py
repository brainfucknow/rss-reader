from datetime import datetime, timedelta, timezone

import pytest
from sqlalchemy import func, inspect, text
from sqlalchemy.exc import IntegrityError
from sqlmodel import Session, delete, select

from app.core.db import engine
from app.feeds.store import IngestEntry, get_or_create_feed, ingest, subscribe
from app.models import Article, Feed, Subscription, User
from tests.utils.feeds import make_user, random_feed_url


def _subscribed_feed_with_article(db: Session) -> tuple[User, Feed]:
    user = make_user(db)
    with Session(engine, expire_on_commit=False) as session:
        feed = get_or_create_feed(session, url=random_feed_url())
        subscribe(session, user_id=user.id, feed_id=feed.id)
        ingest(session, feed_id=feed.id, entries=[IngestEntry(entry_key="e1")])
        session.commit()
    return user, feed


def test_server_defaults(db: Session) -> None:
    user = make_user(db)
    with Session(engine, expire_on_commit=False) as session:
        feed = get_or_create_feed(session, url=random_feed_url())
        subscribe(session, user_id=user.id, feed_id=feed.id)
        [article] = ingest(session, feed_id=feed.id, entries=[IngestEntry("e1")])
        current_xid = session.execute(
            text("SELECT pg_current_xact_id()::text")
        ).scalar_one()
        session.commit()

    assert article.ingest_xid == int(current_xid)
    assert article.first_seen_at is not None
    assert abs(datetime.now(timezone.utc) - article.first_seen_at) < timedelta(
        minutes=1
    )
    assert article.read is False
    assert article.saved is False


def test_feed_delete_restricted(db: Session) -> None:
    _, feed = _subscribed_feed_with_article(db)
    with Session(engine, expire_on_commit=False) as session:
        session.execute(delete(Subscription).where(Subscription.feed_id == feed.id))
        with pytest.raises(IntegrityError):
            session.execute(delete(Feed).where(Feed.id == feed.id))
        session.rollback()


def test_bulk_user_delete_cascades(db: Session) -> None:
    user, _ = _subscribed_feed_with_article(db)
    with Session(engine, expire_on_commit=False) as session:
        # The same SQL-level delete tests/conftest.py runs at teardown.
        session.execute(delete(User).where(User.id == user.id))
        session.commit()
        subscriptions = session.exec(
            select(func.count()).where(Subscription.user_id == user.id)
        ).one()
        articles = session.exec(
            select(func.count()).where(Article.user_id == user.id)
        ).one()
    assert subscriptions == 0
    assert articles == 0


@pytest.mark.parametrize("table", ["subscription", "article"])
def test_unique_id_user_pairs(table: str) -> None:
    uniques = inspect(engine).get_unique_constraints(table)
    assert ["id", "user_id"] in [u["column_names"] for u in uniques]
