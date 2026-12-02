import uuid

from sqlmodel import Session

from app import crud
from app.models import User, UserCreate
from tests.utils.utils import random_email, random_lower_string


def random_feed_url() -> str:
    # Feed rows outlive the test-session user cleanup, so every test needs its own URL.
    return f"https://feeds.example.test/{uuid.uuid4().hex}/rss.xml"


def make_user(db: Session) -> User:
    return crud.create_user(
        session=db,
        user_create=UserCreate(email=random_email(), password=random_lower_string()),
    )
