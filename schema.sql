-- ─── Enums ────────────────────────────────────────────────

CREATE TYPE reaction_type AS ENUM (
    'Agree', 'Disagree', 'Support', 'Inspired', 'Curious'
);

CREATE TYPE user_tier AS ENUM ('free', 'paid');

CREATE TYPE notification_type AS ENUM (
    'remark_on_anchor',
    'remark_on_shelf',
    'reply_on_anchor_remark',
    'reply_on_shelf_remark',
    'append_on_reacted_anchor',
    'append_on_reacted_anchor_remark',
    'append_on_reacted_shelf_remark',
    'append_on_replied_anchor_remark',
    'append_on_replied_shelf_remark',
    'new_follower',
    'shelf_subscription',
    'reaction_on_anchor',
    'reaction_on_shelf',
    'reaction_on_anchor_remark',
    'reaction_on_shelf_remark',
    'reaction_on_anchor_remark_reply',
    'reaction_on_shelf_remark_reply',
    'anchor_remark_referenced',
    'shelf_remark_referenced'
);

-- ─── Languages ────────────────────────────────────────────

CREATE TABLE languages (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code        TEXT NOT NULL UNIQUE,
    name        TEXT NOT NULL
);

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
    position    INTEGER NOT NULL,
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

CREATE TABLE shelf_categorization (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    shelf_id       UUID NOT NULL REFERENCES shelves(id) ON DELETE CASCADE,
    category_id    UUID NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
    subcategory_id UUID REFERENCES subcategories(id) ON DELETE CASCADE
);

CREATE UNIQUE INDEX uq_shelf_categorization_row
    ON shelf_categorization (shelf_id, category_id, subcategory_id) NULLS NOT DISTINCT;

CREATE INDEX idx_shelf_categorization_shelf ON shelf_categorization(shelf_id);
CREATE INDEX idx_shelf_categorization_category ON shelf_categorization(category_id);
CREATE INDEX idx_shelf_categorization_subcategory ON shelf_categorization(subcategory_id);

CREATE OR REPLACE FUNCTION check_shelf_category_limit()
RETURNS TRIGGER AS $$
BEGIN
    IF (SELECT COUNT(DISTINCT category_id) FROM shelf_categorization
        WHERE shelf_id = NEW.shelf_id) >= 2
       AND NOT EXISTS (
           SELECT 1 FROM shelf_categorization
           WHERE shelf_id = NEW.shelf_id AND category_id = NEW.category_id
       )
    THEN
        RAISE EXCEPTION 'A shelf cannot belong to more than 2 categories';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_shelf_category_limit
BEFORE INSERT ON shelf_categorization
FOR EACH ROW EXECUTE FUNCTION check_shelf_category_limit();

CREATE OR REPLACE FUNCTION check_shelf_subcategory_limit()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.subcategory_id IS NOT NULL
       AND (SELECT COUNT(*) FROM shelf_categorization
            WHERE shelf_id = NEW.shelf_id AND subcategory_id IS NOT NULL) >= 2
    THEN
        RAISE EXCEPTION 'A shelf cannot belong to more than 2 subcategories';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_shelf_subcategory_limit
BEFORE INSERT ON shelf_categorization
FOR EACH ROW EXECUTE FUNCTION check_shelf_subcategory_limit();

CREATE OR REPLACE FUNCTION check_shelf_subcategory_matches_category()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.subcategory_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM subcategories
        WHERE id = NEW.subcategory_id AND category_id = NEW.category_id
    ) THEN
        RAISE EXCEPTION 'Subcategory % does not belong to category %', NEW.subcategory_id, NEW.category_id;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_shelf_subcategory_matches_category
BEFORE INSERT ON shelf_categorization
FOR EACH ROW EXECUTE FUNCTION check_shelf_subcategory_matches_category();

CREATE OR REPLACE FUNCTION check_shelf_category_subcategory_exclusivity()
RETURNS TRIGGER AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM shelf_categorization
        WHERE shelf_id = NEW.shelf_id
          AND category_id = NEW.category_id
          AND (subcategory_id IS NULL) != (NEW.subcategory_id IS NULL)
    ) THEN
        RAISE EXCEPTION 'Category % cannot be selected both with and without a subcategory on shelf %', NEW.category_id, NEW.shelf_id;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_shelf_category_subcategory_exclusivity
BEFORE INSERT ON shelf_categorization
FOR EACH ROW EXECUTE FUNCTION check_shelf_category_subcategory_exclusivity();

-- ─── Subscriptions ────────────────────────────────────────

CREATE TABLE category_subscriptions (
    user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    category_id UUID NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, category_id)
);

CREATE TABLE subcategory_subscriptions (
    user_id        UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    subcategory_id UUID NOT NULL REFERENCES subcategories(id) ON DELETE CASCADE,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, subcategory_id)
);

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

CREATE INDEX idx_anchors_shelf ON anchors(shelf_id);
CREATE INDEX idx_anchors_author ON anchors(author_id);

-- ─── Anchor categorization ────────────────────────────────

CREATE TABLE anchor_categorization (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    anchor_id      UUID NOT NULL REFERENCES anchors(id) ON DELETE CASCADE,
    category_id    UUID NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
    subcategory_id UUID REFERENCES subcategories(id) ON DELETE CASCADE
);

CREATE UNIQUE INDEX uq_anchor_categorization_row
    ON anchor_categorization (anchor_id, category_id, subcategory_id) NULLS NOT DISTINCT;

CREATE INDEX idx_anchor_categorization_anchor ON anchor_categorization(anchor_id);
CREATE INDEX idx_anchor_categorization_category ON anchor_categorization(category_id);
CREATE INDEX idx_anchor_categorization_subcategory ON anchor_categorization(subcategory_id);

CREATE OR REPLACE FUNCTION check_anchor_category_limit()
RETURNS TRIGGER AS $$
BEGIN
    IF (SELECT COUNT(DISTINCT category_id) FROM anchor_categorization
        WHERE anchor_id = NEW.anchor_id) >= 2
       AND NOT EXISTS (
           SELECT 1 FROM anchor_categorization
           WHERE anchor_id = NEW.anchor_id AND category_id = NEW.category_id
       )
    THEN
        RAISE EXCEPTION 'An anchor cannot belong to more than 2 categories';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_anchor_category_limit
BEFORE INSERT ON anchor_categorization
FOR EACH ROW EXECUTE FUNCTION check_anchor_category_limit();

CREATE OR REPLACE FUNCTION check_anchor_subcategory_limit()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.subcategory_id IS NOT NULL
       AND (SELECT COUNT(*) FROM anchor_categorization
            WHERE anchor_id = NEW.anchor_id AND subcategory_id IS NOT NULL) >= 2
    THEN
        RAISE EXCEPTION 'An anchor cannot belong to more than 2 subcategories';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_anchor_subcategory_limit
BEFORE INSERT ON anchor_categorization
FOR EACH ROW EXECUTE FUNCTION check_anchor_subcategory_limit();

CREATE OR REPLACE FUNCTION check_anchor_subcategory_matches_category()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.subcategory_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM subcategories
        WHERE id = NEW.subcategory_id AND category_id = NEW.category_id
    ) THEN
        RAISE EXCEPTION 'Subcategory % does not belong to category %', NEW.subcategory_id, NEW.category_id;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_anchor_subcategory_matches_category
BEFORE INSERT ON anchor_categorization
FOR EACH ROW EXECUTE FUNCTION check_anchor_subcategory_matches_category();

CREATE OR REPLACE FUNCTION check_anchor_category_subcategory_exclusivity()
RETURNS TRIGGER AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM anchor_categorization
        WHERE anchor_id = NEW.anchor_id
          AND category_id = NEW.category_id
          AND (subcategory_id IS NULL) != (NEW.subcategory_id IS NULL)
    ) THEN
        RAISE EXCEPTION 'Category % cannot be selected both with and without a subcategory on anchor %', NEW.category_id, NEW.anchor_id;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_anchor_category_subcategory_exclusivity
BEFORE INSERT ON anchor_categorization
FOR EACH ROW EXECUTE FUNCTION check_anchor_category_subcategory_exclusivity();

-- ─── Appends ──────────────────────────────────────────────

CREATE TABLE anchor_appends (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id  UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    anchor_id  UUID NOT NULL REFERENCES anchors(id) ON DELETE CASCADE,
    content    TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_anchor_appends_anchor ON anchor_appends(anchor_id);

CREATE TABLE anchor_remark_appends (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id  UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    remark_id  UUID NOT NULL REFERENCES anchor_remarks(id) ON DELETE CASCADE,
    content    TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_anchor_remark_appends_remark ON anchor_remark_appends(remark_id);

CREATE TABLE shelf_remark_appends (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id  UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    remark_id  UUID NOT NULL REFERENCES shelf_remarks(id) ON DELETE CASCADE,
    content    TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_shelf_remark_appends_remark ON shelf_remark_appends(remark_id);

-- ─── Remarks ──────────────────────────────────────────────

CREATE TABLE anchor_remarks (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id   UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    anchor_id   UUID REFERENCES anchors(id) ON DELETE SET NULL,
    content     TEXT NOT NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (author_id, anchor_id)
);

CREATE INDEX idx_anchor_remarks_anchor ON anchor_remarks(anchor_id);

CREATE TABLE shelf_remarks (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id   UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    shelf_id    UUID REFERENCES shelves(id) ON DELETE SET NULL,
    content     TEXT NOT NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (author_id, shelf_id)
);

CREATE INDEX idx_shelf_remarks_shelf ON shelf_remarks(shelf_id);

CREATE OR REPLACE FUNCTION check_anchor_remark_not_self()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.anchor_id IS NOT NULL AND
       (SELECT author_id FROM anchors WHERE id = NEW.anchor_id) = NEW.author_id THEN
        RAISE EXCEPTION 'A user cannot remark their own anchor';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_anchor_remark_not_self
BEFORE INSERT ON anchor_remarks
FOR EACH ROW EXECUTE FUNCTION check_anchor_remark_not_self();

CREATE OR REPLACE FUNCTION check_shelf_remark_not_self()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.shelf_id IS NOT NULL AND
       (SELECT author_id FROM shelves WHERE id = NEW.shelf_id) = NEW.author_id THEN
        RAISE EXCEPTION 'A user cannot remark their own shelf';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_shelf_remark_not_self
BEFORE INSERT ON shelf_remarks
FOR EACH ROW EXECUTE FUNCTION check_shelf_remark_not_self();

-- ─── Remark references ────────────────────────────────────

CREATE TABLE anchor_remark_references (
    remark_id     UUID NOT NULL REFERENCES anchor_remarks(id) ON DELETE CASCADE,
    referenced_id UUID REFERENCES anchor_remarks(id) ON DELETE SET NULL,
    PRIMARY KEY (remark_id, referenced_id),
    CHECK (remark_id != referenced_id)
);

CREATE OR REPLACE FUNCTION check_anchor_remark_reference_limit()
RETURNS TRIGGER AS $$
BEGIN
    IF (SELECT COUNT(*) FROM anchor_remark_references
        WHERE remark_id = NEW.remark_id) >= 3 THEN
        RAISE EXCEPTION 'A remark cannot reference more than 3 remarks';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_anchor_remark_reference_limit
BEFORE INSERT ON anchor_remark_references
FOR EACH ROW EXECUTE FUNCTION check_anchor_remark_reference_limit();

CREATE TABLE shelf_remark_references (
    remark_id     UUID NOT NULL REFERENCES shelf_remarks(id) ON DELETE CASCADE,
    referenced_id UUID REFERENCES shelf_remarks(id) ON DELETE SET NULL,
    PRIMARY KEY (remark_id, referenced_id),
    CHECK (remark_id != referenced_id)
);

CREATE OR REPLACE FUNCTION check_shelf_remark_reference_limit()
RETURNS TRIGGER AS $$
BEGIN
    IF (SELECT COUNT(*) FROM shelf_remark_references
        WHERE remark_id = NEW.remark_id) >= 3 THEN
        RAISE EXCEPTION 'A remark cannot reference more than 3 remarks';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_shelf_remark_reference_limit
BEFORE INSERT ON shelf_remark_references
FOR EACH ROW EXECUTE FUNCTION check_shelf_remark_reference_limit();

-- ─── Replies ──────────────────────────────────────────────

CREATE TABLE anchor_remark_replies (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id  UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    remark_id  UUID NOT NULL REFERENCES anchor_remarks(id) ON DELETE CASCADE,
    content    TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_anchor_remark_replies_remark ON anchor_remark_replies(remark_id);

CREATE TABLE shelf_remark_replies (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id  UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    remark_id  UUID NOT NULL REFERENCES shelf_remarks(id) ON DELETE CASCADE,
    content    TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_shelf_remark_replies_remark ON shelf_remark_replies(remark_id);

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

CREATE TABLE anchor_remark_reactions (
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    remark_id  UUID NOT NULL REFERENCES anchor_remarks(id) ON DELETE CASCADE,
    type       reaction_type NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, remark_id)
);

CREATE TABLE shelf_remark_reactions (
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    remark_id  UUID NOT NULL REFERENCES shelf_remarks(id) ON DELETE CASCADE,
    type       reaction_type NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, remark_id)
);

CREATE TABLE anchor_remark_reply_reactions (
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    reply_id   UUID NOT NULL REFERENCES anchor_remark_replies(id) ON DELETE CASCADE,
    type       reaction_type NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, reply_id)
);

CREATE TABLE shelf_remark_reply_reactions (
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    reply_id   UUID NOT NULL REFERENCES shelf_remark_replies(id) ON DELETE CASCADE,
    type       reaction_type NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, reply_id)
);

CREATE TABLE anchor_append_reactions (
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    append_id  UUID NOT NULL REFERENCES anchor_appends(id) ON DELETE CASCADE,
    type       reaction_type NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, append_id)
);

CREATE TABLE anchor_remark_append_reactions (
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    append_id  UUID NOT NULL REFERENCES anchor_remark_appends(id) ON DELETE CASCADE,
    type       reaction_type NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, append_id)
);

CREATE TABLE shelf_remark_append_reactions (
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    append_id  UUID NOT NULL REFERENCES shelf_remark_appends(id) ON DELETE CASCADE,
    type       reaction_type NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, append_id)
);

-- ─── Bookmarks ────────────────────────────────────────────

CREATE TABLE anchor_bookmarks (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    anchor_id  UUID REFERENCES anchors(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (user_id, anchor_id)
);

CREATE TABLE anchor_remark_bookmarks (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    remark_id  UUID REFERENCES anchor_remarks(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (user_id, remark_id)
);

CREATE TABLE shelf_remark_bookmarks (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    remark_id  UUID REFERENCES shelf_remarks(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (user_id, remark_id)
);

CREATE OR REPLACE FUNCTION check_bookmark_limit()
RETURNS TRIGGER AS $$
DECLARE
    current_limit INTEGER;
    current_count INTEGER;
BEGIN
    SELECT bookmark_limit INTO current_limit FROM users WHERE id = NEW.user_id;

    SELECT
        (SELECT COUNT(*) FROM anchor_bookmarks WHERE user_id = NEW.user_id) +
        (SELECT COUNT(*) FROM anchor_remark_bookmarks WHERE user_id = NEW.user_id) +
        (SELECT COUNT(*) FROM shelf_remark_bookmarks WHERE user_id = NEW.user_id)
    INTO current_count;

    IF current_count >= current_limit THEN
        RAISE EXCEPTION 'User % has reached their bookmark limit of %', NEW.user_id, current_limit;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER enforce_anchor_bookmark_limit
BEFORE INSERT ON anchor_bookmarks
FOR EACH ROW EXECUTE FUNCTION check_bookmark_limit();

CREATE TRIGGER enforce_anchor_remark_bookmark_limit
BEFORE INSERT ON anchor_remark_bookmarks
FOR EACH ROW EXECUTE FUNCTION check_bookmark_limit();

CREATE TRIGGER enforce_shelf_remark_bookmark_limit
BEFORE INSERT ON shelf_remark_bookmarks
FOR EACH ROW EXECUTE FUNCTION check_bookmark_limit();

-- ─── Drafts ───────────────────────────────────────────────

CREATE TABLE drafts (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id      UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    title          TEXT NOT NULL DEFAULT '',
    content        TEXT NOT NULL DEFAULT '',
    language_id    UUID NOT NULL REFERENCES languages(id) ON DELETE RESTRICT,
    shelf_id       UUID REFERENCES shelves(id) ON DELETE SET NULL,
    categorization JSONB,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_drafts_author ON drafts(author_id);

-- ─── Notifications ────────────────────────────────────────

CREATE TABLE notifications (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    type        notification_type NOT NULL,
    actor_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    target_id   UUID,
    read        BOOLEAN NOT NULL DEFAULT false,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_notifications_user
    ON notifications(user_id, read, created_at DESC);

CREATE INDEX idx_notifications_target ON notifications(target_id);

CREATE OR REPLACE FUNCTION cleanup_notifications_for_anchor()
RETURNS TRIGGER AS $$
BEGIN
    DELETE FROM notifications
    WHERE target_id = OLD.id
      AND type IN ('append_on_reacted_anchor', 'reaction_on_anchor');
    RETURN OLD;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER cleanup_notifications_on_anchor_delete
BEFORE DELETE ON anchors
FOR EACH ROW EXECUTE FUNCTION cleanup_notifications_for_anchor();

CREATE OR REPLACE FUNCTION cleanup_notifications_for_shelf()
RETURNS TRIGGER AS $$
BEGIN
    DELETE FROM notifications
    WHERE target_id = OLD.id
      AND type IN ('shelf_subscription', 'reaction_on_shelf');
    RETURN OLD;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER cleanup_notifications_on_shelf_delete
BEFORE DELETE ON shelves
FOR EACH ROW EXECUTE FUNCTION cleanup_notifications_for_shelf();

CREATE OR REPLACE FUNCTION cleanup_notifications_for_anchor_remark()
RETURNS TRIGGER AS $$
BEGIN
    DELETE FROM notifications
    WHERE target_id = OLD.id
      AND type IN (
          'remark_on_anchor',
          'reply_on_anchor_remark',
          'append_on_replied_anchor_remark',
          'reaction_on_anchor_remark',
          'anchor_remark_referenced'
      );
    RETURN OLD;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER cleanup_notifications_on_anchor_remark_delete
BEFORE DELETE ON anchor_remarks
FOR EACH ROW EXECUTE FUNCTION cleanup_notifications_for_anchor_remark();

CREATE OR REPLACE FUNCTION cleanup_notifications_for_shelf_remark()
RETURNS TRIGGER AS $$
BEGIN
    DELETE FROM notifications
    WHERE target_id = OLD.id
      AND type IN (
          'remark_on_shelf',
          'reply_on_shelf_remark',
          'append_on_replied_shelf_remark',
          'reaction_on_shelf_remark',
          'shelf_remark_referenced'
      );
    RETURN OLD;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER cleanup_notifications_on_shelf_remark_delete
BEFORE DELETE ON shelf_remarks
FOR EACH ROW EXECUTE FUNCTION cleanup_notifications_for_shelf_remark();

CREATE OR REPLACE FUNCTION cleanup_notifications_for_anchor_remark_reply()
RETURNS TRIGGER AS $$
BEGIN
    DELETE FROM notifications
    WHERE target_id = OLD.id
      AND type = 'reaction_on_anchor_remark_reply';
    RETURN OLD;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER cleanup_notifications_on_anchor_remark_reply_delete
BEFORE DELETE ON anchor_remark_replies
FOR EACH ROW EXECUTE FUNCTION cleanup_notifications_for_anchor_remark_reply();

CREATE OR REPLACE FUNCTION cleanup_notifications_for_shelf_remark_reply()
RETURNS TRIGGER AS $$
BEGIN
    DELETE FROM notifications
    WHERE target_id = OLD.id
      AND type = 'reaction_on_shelf_remark_reply';
    RETURN OLD;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER cleanup_notifications_on_shelf_remark_reply_delete
BEFORE DELETE ON shelf_remark_replies
FOR EACH ROW EXECUTE FUNCTION cleanup_notifications_for_shelf_remark_reply();

CREATE OR REPLACE FUNCTION cleanup_notifications_for_anchor_remark_append()
RETURNS TRIGGER AS $$
BEGIN
    DELETE FROM notifications
    WHERE target_id = OLD.id
      AND type = 'append_on_reacted_anchor_remark';
    RETURN OLD;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER cleanup_notifications_on_anchor_remark_append_delete
BEFORE DELETE ON anchor_remark_appends
FOR EACH ROW EXECUTE FUNCTION cleanup_notifications_for_anchor_remark_append();

CREATE OR REPLACE FUNCTION cleanup_notifications_for_shelf_remark_append()
RETURNS TRIGGER AS $$
BEGIN
    DELETE FROM notifications
    WHERE target_id = OLD.id
      AND type = 'append_on_reacted_shelf_remark';
    RETURN OLD;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER cleanup_notifications_on_shelf_remark_append_delete
BEFORE DELETE ON shelf_remark_appends
FOR EACH ROW EXECUTE FUNCTION cleanup_notifications_for_shelf_remark_append();

CREATE OR REPLACE FUNCTION cleanup_notifications_for_followed_user()
RETURNS TRIGGER AS $$
BEGIN
    DELETE FROM notifications
    WHERE target_id = OLD.id
      AND type = 'new_follower';
    RETURN OLD;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER cleanup_notifications_on_user_delete
BEFORE DELETE ON users
FOR EACH ROW EXECUTE FUNCTION cleanup_notifications_for_followed_user();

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
