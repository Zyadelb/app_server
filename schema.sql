-- ─── Extensions ───────────────────────────────────────────

-- Not needed on PostgreSQL 13+, included as a safeguard
-- CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE languages (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code        TEXT NOT NULL UNIQUE,  -- e.g. 'en', 'ar', 'de'
    name        TEXT NOT NULL          -- e.g. 'English', 'Arabic', 'German'
);

-- ─── Enums ────────────────────────────────────────────────

CREATE TYPE reaction_type AS ENUM (
    'Agree', 'Disagree', 'Support', 'Inspired', 'Curious'
);

CREATE TYPE append_target AS ENUM ('anchor', 'remark');

CREATE TYPE bookmark_target AS ENUM ('anchor', 'remark');

CREATE TYPE user_tier AS ENUM ('free', 'paid');

-- ─── Users ────────────────────────────────────────────────

CREATE TABLE users (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    username        TEXT NOT NULL UNIQUE,
    email           TEXT NOT NULL UNIQUE,
    password        TEXT NOT NULL,
    bio             TEXT,
    profile_picture TEXT,
    cover           TEXT,
    tier            user_tier NOT NULL DEFAULT 'free',
    bookmark_limit  INTEGER NOT NULL DEFAULT 3,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE user_languages (
    user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    language_id UUID NOT NULL REFERENCES languages(id) ON DELETE CASCADE,
    position    INTEGER NOT NULL,  -- 1 = most preferred
    PRIMARY KEY (user_id, language_id)
);

-- ─── Categories ───────────────────────────────────────────

CREATE TABLE categories (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name        TEXT NOT NULL UNIQUE,
    thumbnail   TEXT,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE subcategories (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    category_id UUID NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
    name        TEXT NOT NULL,
    thumbnail   TEXT,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (category_id, name)
);

-- ─── User follows ─────────────────────────────────────────

CREATE TABLE user_follows (
    follower_id     UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    following_id    UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (follower_id, following_id),
    CHECK (follower_id != following_id)
);

-- ─── Shelves ──────────────────────────────────────────────

CREATE TABLE shelves (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id   UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    language_id UUID NOT NULL REFERENCES languages(id) ON DELETE RESTRICT,
    title       TEXT NOT NULL,
    description TEXT NOT NULL,
    searchable  BOOLEAN NOT NULL DEFAULT true,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ─── Shelf categorization ─────────────────────────────────

CREATE TABLE shelf_categories (
    shelf_id    UUID NOT NULL REFERENCES shelves(id) ON DELETE RESTRICT,
    category_id UUID NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
    PRIMARY KEY (shelf_id, category_id)
);

CREATE TABLE shelf_subcategories (
    shelf_id       UUID NOT NULL REFERENCES shelves(id) ON DELETE RESTRICT,
    subcategory_id UUID NOT NULL REFERENCES subcategories(id) ON DELETE CASCADE,
    PRIMARY KEY (shelf_id, subcategory_id)
);

CREATE OR REPLACE FUNCTION check_shelf_category_limit()
RETURNS TRIGGER AS $$
BEGIN
    IF (SELECT COUNT(*) FROM shelf_categories
        WHERE shelf_id = NEW.shelf_id) >= 2 THEN
        RAISE EXCEPTION 'A shelf cannot belong to more than 2 categories';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_shelf_category_limit
BEFORE INSERT ON shelf_categories
FOR EACH ROW EXECUTE FUNCTION check_shelf_category_limit();

CREATE OR REPLACE FUNCTION check_shelf_subcategory_limit()
RETURNS TRIGGER AS $$
BEGIN
    IF (SELECT COUNT(*) FROM shelf_subcategories
        WHERE shelf_id = NEW.shelf_id) >= 3 THEN
        RAISE EXCEPTION 'A shelf cannot belong to more than 3 subcategories';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_shelf_subcategory_limit
BEFORE INSERT ON shelf_subcategories
FOR EACH ROW EXECUTE FUNCTION check_shelf_subcategory_limit();

-- ─── Subscriptions ────────────────────────────────────────

CREATE TABLE category_subscriptions (
    user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    category_id UUID NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, category_id)
);

-- direct subscriptions to a subcategory, independent of any category subscription
CREATE TABLE subcategory_subscriptions (
    user_id        UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    subcategory_id UUID NOT NULL REFERENCES subcategories(id) ON DELETE CASCADE,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, subcategory_id)
);

-- explicit opt-outs from a category's inherited subcategory subscription
CREATE TABLE subcategory_exclusions (
    user_id        UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    subcategory_id UUID NOT NULL REFERENCES subcategories(id) ON DELETE CASCADE,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, subcategory_id)
);


CREATE TABLE shelf_subscriptions (
    user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    shelf_id    UUID NOT NULL REFERENCES shelves(id) ON DELETE CASCADE,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, shelf_id)
);

-- ─── Anchors ──────────────────────────────────────────────

CREATE TABLE anchors (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    title       TEXT NOT NULL,
    author_id   UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    shelf_id    UUID REFERENCES shelves(id) ON DELETE RESTRICT,
    language_id UUID NOT NULL REFERENCES languages(id) ON DELETE RESTRICT,
    content     TEXT NOT NULL,
    searchable  BOOLEAN NOT NULL DEFAULT true,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ─── Anchor categorization ────────────────────────────────

CREATE TABLE anchor_categories (
    anchor_id   UUID NOT NULL REFERENCES anchors(id) ON DELETE RESTRICT,
    category_id UUID NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
    PRIMARY KEY (anchor_id, category_id)
);

CREATE TABLE anchor_subcategories (
    anchor_id      UUID NOT NULL REFERENCES anchors(id) ON DELETE RESTRICT,
    subcategory_id UUID NOT NULL REFERENCES subcategories(id) ON DELETE CASCADE,
    PRIMARY KEY (anchor_id, subcategory_id)
);

CREATE OR REPLACE FUNCTION check_anchor_category_limit()
RETURNS TRIGGER AS $$
BEGIN
    IF (SELECT COUNT(*) FROM anchor_categories
        WHERE anchor_id = NEW.anchor_id) >= 2 THEN
        RAISE EXCEPTION 'An anchor cannot belong to more than 2 categories';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_anchor_category_limit
BEFORE INSERT ON anchor_categories
FOR EACH ROW EXECUTE FUNCTION check_anchor_category_limit();

CREATE OR REPLACE FUNCTION check_anchor_subcategory_limit()
RETURNS TRIGGER AS $$
BEGIN
    IF (SELECT COUNT(*) FROM anchor_subcategories
        WHERE anchor_id = NEW.anchor_id) >= 3 THEN
        RAISE EXCEPTION 'An anchor cannot belong to more than 3 subcategories';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_anchor_subcategory_limit
BEFORE INSERT ON anchor_subcategories
FOR EACH ROW EXECUTE FUNCTION check_anchor_subcategory_limit();

-- ─── Appends ──────────────────────────────────────────────

CREATE TABLE appends (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id   UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    target_type append_target NOT NULL,
    target_id   UUID NOT NULL,
    content     TEXT NOT NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_appends_target ON appends(target_type, target_id);

-- ─── Remarks ──────────────────────────────────────────────

CREATE TABLE remarks (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id   UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    anchor_id   UUID REFERENCES anchors(id) ON DELETE SET NULL,
    content     TEXT NOT NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (author_id, anchor_id)
);

CREATE OR REPLACE FUNCTION check_remark_not_self()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.anchor_id IS NOT NULL AND
       (SELECT author_id FROM anchors
        WHERE id = NEW.anchor_id) = NEW.author_id THEN
        RAISE EXCEPTION 'A user cannot remark their own anchor';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_remark_not_self
BEFORE INSERT ON remarks
FOR EACH ROW EXECUTE FUNCTION check_remark_not_self();

-- ─── Sentinel remark ──────────────────────────────────────
-- Run this after creating your moderator account.
-- Replace the author_id value with your actual moderator UUID.
--
-- INSERT INTO remarks (id, author_id, anchor_id, content, created_at)
-- VALUES (
--     '00000000-0000-0000-0000-000000000000',
--     '<moderator-uuid>',
--     NULL,
--     '[deleted]',
--     now()
-- );

-- ─── Remark references ────────────────────────────────────

CREATE TABLE remark_references (
    remark_id     UUID NOT NULL REFERENCES remarks(id) ON DELETE CASCADE,
    referenced_id UUID NOT NULL DEFAULT '00000000-0000-0000-0000-000000000000'
                      REFERENCES remarks(id) ON DELETE SET DEFAULT,
    PRIMARY KEY (remark_id, referenced_id),
    CHECK (remark_id != referenced_id)
);

CREATE OR REPLACE FUNCTION check_remark_reference_limit()
RETURNS TRIGGER AS $$
BEGIN
    IF (SELECT COUNT(*) FROM remark_references
        WHERE remark_id = NEW.remark_id) >= 3 THEN
        RAISE EXCEPTION 'A remark cannot reference more than 3 remarks';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_remark_reference_limit
BEFORE INSERT ON remark_references
FOR EACH ROW EXECUTE FUNCTION check_remark_reference_limit();

-- ─── Replies ──────────────────────────────────────────────

CREATE TABLE replies (
    id        UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    remark_id UUID NOT NULL REFERENCES remarks(id) ON DELETE CASCADE,
    content   TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ─── Reactions ────────────────────────────────────────────

CREATE TABLE anchor_reactions (
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    anchor_id  UUID NOT NULL REFERENCES anchors(id) ON DELETE CASCADE,
    type       reaction_type NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, anchor_id)
);

CREATE TABLE shelf_reactions (
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    shelf_id   UUID NOT NULL REFERENCES shelves(id) ON DELETE CASCADE,
    type       reaction_type NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, shelf_id)
);

CREATE TABLE remark_reactions (
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    remark_id  UUID NOT NULL REFERENCES remarks(id) ON DELETE CASCADE,
    type       reaction_type NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, remark_id)
);

CREATE TABLE reply_reactions (
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    reply_id   UUID NOT NULL REFERENCES replies(id) ON DELETE CASCADE,
    type       reaction_type NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, reply_id)
);

CREATE TABLE append_reactions (
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    append_id  UUID NOT NULL REFERENCES appends(id) ON DELETE CASCADE,
    type       reaction_type NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, append_id)
);

-- ─── Bookmarks ────────────────────────────────────────────

CREATE TABLE bookmarks (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    target_type bookmark_target NOT NULL,
    target_id   UUID NOT NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (user_id, target_type, target_id)
);

CREATE INDEX idx_bookmarks_user ON bookmarks(user_id);

-- ─── Drafts ───────────────────────────────────────────────

CREATE TABLE drafts (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id   UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    shelf_id    UUID REFERENCES shelves(id) ON DELETE SET NULL,
    language_id UUID NOT NULL REFERENCES languages(id) ON DELETE RESTRICT,
    content     TEXT NOT NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_drafts_author ON drafts(author_id);

CREATE TABLE draft_categories (
    draft_id    UUID NOT NULL REFERENCES drafts(id) ON DELETE CASCADE,
    category_id UUID NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
    PRIMARY KEY (draft_id, category_id)
);

CREATE TABLE draft_subcategories (
    draft_id       UUID NOT NULL REFERENCES drafts(id) ON DELETE CASCADE,
    subcategory_id UUID NOT NULL REFERENCES subcategories(id) ON DELETE CASCADE,
    PRIMARY KEY (draft_id, subcategory_id)
);

CREATE OR REPLACE FUNCTION check_draft_category_limit()
RETURNS TRIGGER AS $$
BEGIN
    IF (SELECT COUNT(*) FROM draft_categories
        WHERE draft_id = NEW.draft_id) >= 2 THEN
        RAISE EXCEPTION 'A draft cannot belong to more than 2 categories';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_draft_category_limit
BEFORE INSERT ON draft_categories
FOR EACH ROW EXECUTE FUNCTION check_draft_category_limit();

CREATE OR REPLACE FUNCTION check_draft_subcategory_limit()
RETURNS TRIGGER AS $$
BEGIN
    IF (SELECT COUNT(*) FROM draft_subcategories
        WHERE draft_id = NEW.draft_id) >= 3 THEN
        RAISE EXCEPTION 'A draft cannot belong to more than 3 subcategories';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_draft_subcategory_limit
BEFORE INSERT ON draft_subcategories
FOR EACH ROW EXECUTE FUNCTION check_draft_subcategory_limit();

-- ─── Notifications ────────────────────────────────────────

CREATE TYPE notification_type AS ENUM (
    'remark_on_anchor',
    'reply_on_remark',
    'append_on_reacted_anchor',
    'append_on_replied_remark',
    'new_follower',
    'shelf_subscription',
    'reaction_on_content',
    'remark_referenced'
);

CREATE TABLE notifications (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    type        notification_type NOT NULL,
    actor_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    target_id   UUID,
    target_type TEXT,
    read        BOOLEAN NOT NULL DEFAULT false,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_notifications_user
    ON notifications(user_id, read, created_at DESC);

-- ─── Statistics ────────────────────────────────────────

CREATE TABLE anchor_impressions (
    anchor_id  UUID NOT NULL REFERENCES anchors(id) ON DELETE CASCADE,
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (anchor_id, user_id)
);

CREATE TABLE anchor_views (
    anchor_id  UUID NOT NULL REFERENCES anchors(id) ON DELETE CASCADE,
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (anchor_id, user_id)
);

CREATE INDEX idx_anchor_impressions ON anchor_impressions(anchor_id);
CREATE INDEX idx_anchor_views ON anchor_views(anchor_id);
