from sqlmodel import Session

from app.core.db import engine
from app.feeds.store import (
    IngestEntry,
    get_or_create_feed,
    ingest,
    set_article_state,
    subscribe,
    visible_articles,
)
from tests.utils.feeds import make_user, random_feed_url


def test_tracer_subscribe_ingest_read(db: Session) -> None:
    user = make_user(db)
    with Session(engine, expire_on_commit=False) as session:
        feed = get_or_create_feed(session, url=random_feed_url())
        subscription, created = subscribe(session, user_id=user.id, feed_id=feed.id)
        new = ingest(
            session,
            feed_id=feed.id,
            entries=[IngestEntry("e1", title="First"), IngestEntry("e2")],
        )
        # Checked before set_article_state, which updates the same identity-mapped rows.
        started_unread = all(not a.read and not a.saved for a in new)
        updated = set_article_state(
            session, user_id=user.id, article_id=new[0].id, read=True
        )
        session.commit()

        visible = session.exec(
            visible_articles(user_id=user.id, scope="followed")
        ).all()

    assert created is True
    assert subscription.user_id == user.id
    assert len(new) == 2
    assert started_unread
    assert updated is not None and updated.read is True
    assert {a.id for a in visible} == {a.id for a in new}
    assert sum(a.read for a in visible) == 1
