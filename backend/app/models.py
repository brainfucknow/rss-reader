import uuid
from datetime import datetime

from pydantic import EmailStr
from sqlalchemy import (
    CHAR,
    Boolean,
    Column,
    DateTime,
    String,
    Text,
    UniqueConstraint,
    false,
    func,
    text,
)
from sqlmodel import Field, Relationship, SQLModel

from app.feeds.pgtypes import Xid8


# Shared properties
class UserBase(SQLModel):
    email: EmailStr = Field(unique=True, index=True, max_length=255)
    is_active: bool = True
    is_superuser: bool = False
    full_name: str | None = Field(default=None, max_length=255)


# Properties to receive via API on creation
class UserCreate(UserBase):
    password: str = Field(min_length=8, max_length=128)


class UserRegister(SQLModel):
    email: EmailStr = Field(max_length=255)
    password: str = Field(min_length=8, max_length=128)
    full_name: str | None = Field(default=None, max_length=255)


# Properties to receive via API on update, all are optional
class UserUpdate(UserBase):
    email: EmailStr | None = Field(default=None, max_length=255)  # type: ignore
    password: str | None = Field(default=None, min_length=8, max_length=128)


class UserUpdateMe(SQLModel):
    full_name: str | None = Field(default=None, max_length=255)
    email: EmailStr | None = Field(default=None, max_length=255)


class UpdatePassword(SQLModel):
    current_password: str = Field(min_length=8, max_length=128)
    new_password: str = Field(min_length=8, max_length=128)


# Database model, database table inferred from class name
class User(UserBase, table=True):
    id: uuid.UUID = Field(default_factory=uuid.uuid4, primary_key=True)
    hashed_password: str
    items: list["Item"] = Relationship(back_populates="owner", cascade_delete=True)


# Properties to return via API, id is always required
class UserPublic(UserBase):
    id: uuid.UUID


class UsersPublic(SQLModel):
    data: list[UserPublic]
    count: int


# Shared properties
class ItemBase(SQLModel):
    title: str = Field(min_length=1, max_length=255)
    description: str | None = Field(default=None, max_length=255)


# Properties to receive on item creation
class ItemCreate(ItemBase):
    pass


# Properties to receive on item update
class ItemUpdate(ItemBase):
    title: str | None = Field(default=None, min_length=1, max_length=255)  # type: ignore


# Database model, database table inferred from class name
class Item(ItemBase, table=True):
    id: uuid.UUID = Field(default_factory=uuid.uuid4, primary_key=True)
    owner_id: uuid.UUID = Field(
        foreign_key="user.id", nullable=False, ondelete="CASCADE"
    )
    owner: User | None = Relationship(back_populates="items")


# Properties to return via API, id is always required
class ItemPublic(ItemBase):
    id: uuid.UUID
    owner_id: uuid.UUID


class ItemsPublic(SQLModel):
    data: list[ItemPublic]
    count: int


# Feeds are shared; subscriptions and articles belong to one account.
# No Relationship lists on User: routes/users.py deletes users through the ORM, and
# the database ON DELETE CASCADE does the work without loading rows.
class Feed(SQLModel, table=True):
    id: uuid.UUID = Field(default_factory=uuid.uuid4, primary_key=True)
    url: str = Field(sa_column=Column(String(2048), nullable=False, unique=True))
    title: str | None = Field(default=None, sa_column=Column(String(512)))
    site_url: str | None = Field(default=None, sa_column=Column(String(2048)))
    created_at: datetime | None = Field(
        default=None,
        sa_column=Column(
            DateTime(timezone=True), nullable=False, server_default=func.now()
        ),
    )


class Subscription(SQLModel, table=True):
    __table_args__ = (
        UniqueConstraint("user_id", "feed_id"),
        UniqueConstraint("id", "user_id"),
    )

    id: uuid.UUID = Field(default_factory=uuid.uuid4, primary_key=True)
    user_id: uuid.UUID = Field(foreign_key="user.id", ondelete="CASCADE")
    feed_id: uuid.UUID = Field(foreign_key="feed.id", ondelete="RESTRICT")
    created_at: datetime | None = Field(
        default=None,
        sa_column=Column(
            DateTime(timezone=True), nullable=False, server_default=func.now()
        ),
    )


class Article(SQLModel, table=True):
    __table_args__ = (
        UniqueConstraint("user_id", "feed_id", "entry_key_hash"),
        UniqueConstraint("id", "user_id"),
    )

    id: uuid.UUID = Field(default_factory=uuid.uuid4, primary_key=True)
    user_id: uuid.UUID = Field(foreign_key="user.id", ondelete="CASCADE")
    feed_id: uuid.UUID = Field(foreign_key="feed.id", ondelete="RESTRICT")
    entry_key: str = Field(sa_column=Column(Text, nullable=False))
    entry_key_hash: str = Field(sa_column=Column(CHAR(64), nullable=False))
    title: str | None = Field(default=None, sa_column=Column(Text))
    url: str | None = Field(default=None, sa_column=Column(String(2048)))
    author: str | None = Field(default=None, sa_column=Column(String(512)))
    summary: str | None = Field(default=None, sa_column=Column(Text))
    content: str | None = Field(default=None, sa_column=Column(Text))
    published_at: datetime | None = Field(
        default=None, sa_column=Column(DateTime(timezone=True))
    )
    # Set by the database: when this reader received the entry, and the inserting
    # transaction (a commit-ordered cutoff for mark-section-read, #37).
    first_seen_at: datetime | None = Field(
        default=None,
        sa_column=Column(
            DateTime(timezone=True),
            nullable=False,
            server_default=text("clock_timestamp()"),
        ),
    )
    ingest_xid: int | None = Field(
        default=None,
        sa_column=Column(
            Xid8(), nullable=False, server_default=text("pg_current_xact_id()")
        ),
    )
    read: bool = Field(
        default=False, sa_column=Column(Boolean, nullable=False, server_default=false())
    )
    saved: bool = Field(
        default=False, sa_column=Column(Boolean, nullable=False, server_default=false())
    )


# Generic message
class Message(SQLModel):
    message: str


# JSON payload containing access token
class Token(SQLModel):
    access_token: str
    token_type: str = "bearer"


# Contents of JWT token
class TokenPayload(SQLModel):
    sub: str | None = None


class NewPassword(SQLModel):
    token: str
    new_password: str = Field(min_length=8, max_length=128)
