part of 'journal.dart';

// Apply the identical migration to new libraries, existing V1 libraries and
// the in-memory reference used to verify V2 snapshots. Never rewrite V1 SQL.
const _version = 2;
const _upgradeV2 = '''
BEGIN IMMEDIATE;
ALTER TABLE entries ADD COLUMN favorite INTEGER NOT NULL DEFAULT 0 CHECK (favorite IN (0,1));
ALTER TABLE entries ADD COLUMN first_time INTEGER NOT NULL DEFAULT 0 CHECK (first_time IN (0,1));
ALTER TABLE entries ADD COLUMN is_private INTEGER NOT NULL DEFAULT 0 CHECK (is_private IN (0,1));
CREATE VIEW public_entries AS SELECT * FROM entries WHERE is_private=0;
-- Remember private use even if the final private entry is later purged.
-- A shared label remains visible while attached to a public entry.
ALTER TABLE tags ADD COLUMN private_use INTEGER NOT NULL DEFAULT 0 CHECK(private_use IN (0,1));
ALTER TABLE categories ADD COLUMN private_use INTEGER NOT NULL DEFAULT 0 CHECK(private_use IN (0,1));
CREATE TRIGGER label_privacy AFTER UPDATE OF is_private,category_id ON entries
WHEN NEW.is_private=1
BEGIN
    UPDATE categories SET private_use=1 WHERE id=NEW.category_id;
    UPDATE tags SET private_use=1 WHERE id IN (SELECT tag_id FROM entry_tags WHERE entry_id=NEW.id);
END;
CREATE TRIGGER tag_privacy AFTER INSERT ON entry_tags
WHEN (SELECT is_private FROM entries WHERE id=NEW.entry_id)=1
BEGIN
    UPDATE tags SET private_use=1 WHERE id=NEW.tag_id;
END;
CREATE TRIGGER entry_marks_changed AFTER UPDATE OF favorite,first_time,is_private ON entries
WHEN OLD.favorite<>NEW.favorite OR OLD.first_time<>NEW.first_time OR OLD.is_private<>NEW.is_private
BEGIN
    INSERT INTO record_change VALUES ('entry',NEW.id,'upsert');
END;

CREATE TABLE entry_traits (
    entry_id TEXT NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK(kind IN ('mood','state')),
    value TEXT NOT NULL CHECK(length(trim(value)) BETWEEN 1 AND 64),
    position INTEGER NOT NULL CHECK(position>=0 AND (kind!='mood' OR position IN (0,1))),
    PRIMARY KEY(entry_id,kind,value),
    UNIQUE(entry_id,kind,position)
);
CREATE INDEX traits_lookup ON entry_traits(kind,value,entry_id);
CREATE TRIGGER traits_immutable BEFORE UPDATE ON entry_traits
BEGIN
    SELECT RAISE(ABORT,'replace traits instead of editing');
END;
CREATE TRIGGER traits_insert AFTER INSERT ON entry_traits
BEGIN
    INSERT INTO record_change VALUES ('entry',NEW.entry_id,'upsert');
END;
CREATE TRIGGER traits_delete AFTER DELETE ON entry_traits
BEGIN
    INSERT INTO record_change VALUES ('entry',OLD.entry_id,'upsert');
END;

ALTER TABLE media_assets ADD COLUMN audio_title TEXT NOT NULL DEFAULT '' CHECK(kind='audio' OR audio_title='');
ALTER TABLE media_assets ADD COLUMN audio_category TEXT NOT NULL DEFAULT '' CHECK(kind='audio' OR audio_category='');
ALTER TABLE media_assets ADD COLUMN audio_favorite INTEGER NOT NULL DEFAULT 0 CHECK(audio_favorite=0 OR (kind='audio' AND audio_favorite=1));
CREATE TRIGGER audio_changed AFTER UPDATE OF audio_title,audio_category,audio_favorite ON media_assets
WHEN OLD.audio_title<>NEW.audio_title OR OLD.audio_category<>NEW.audio_category OR OLD.audio_favorite<>NEW.audio_favorite
BEGIN
    INSERT INTO record_change VALUES ('entry',NEW.entry_id,'upsert');
END;
PRAGMA user_version=2;
COMMIT;
''';
