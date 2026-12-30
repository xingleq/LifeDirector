part of 'journal.dart';

const _version = 3;

// Keep the original record_change view and its INSTEAD OF trigger intact.
// Recreate its backing table under the same name, preserving sparse revisions.
final _upgradeV3 =
    '''
BEGIN IMMEDIATE;
CREATE TEMP TABLE prior_changes AS SELECT * FROM local_changes;
CREATE TEMP TABLE prior_seq AS SELECT seq FROM sqlite_sequence WHERE name='local_changes';
DROP TABLE local_changes;
CREATE TABLE local_changes (
 revision INTEGER PRIMARY KEY AUTOINCREMENT,
 entity_type TEXT NOT NULL CHECK(entity_type IN ('entry','category','tag','story','capsule')),
 entity_id TEXT NOT NULL,
 operation TEXT NOT NULL CHECK(operation IN ('upsert','purge')),
 UNIQUE(entity_type,entity_id)
);
INSERT INTO local_changes SELECT * FROM prior_changes;
UPDATE sqlite_sequence SET seq=max(seq,coalesce((SELECT seq FROM prior_seq),0)) WHERE name='local_changes';
DROP TABLE prior_changes;
DROP TABLE prior_seq;

CREATE TABLE stories(
 id TEXT PRIMARY KEY NOT NULL,
 kind TEXT NOT NULL CHECK(kind IN ('chapter','person','wish')),
 title TEXT NOT NULL CHECK(length(trim(title))>0),
 intro TEXT NOT NULL DEFAULT '',
 start_day INTEGER, end_day INTEGER,
 closing TEXT NOT NULL DEFAULT '',
 finished_day INTEGER,
 paused INTEGER NOT NULL DEFAULT 0 CHECK(paused=0 OR (kind='wish' AND finished_day IS NULL AND paused=1)),
 manual INTEGER NOT NULL DEFAULT 0 CHECK(manual=0 OR (kind='person' AND manual=1)),
 cover_id TEXT REFERENCES media_assets(id) ON DELETE SET NULL,
 updated_at INTEGER NOT NULL
);
CREATE TABLE story_entries(
 story_id TEXT NOT NULL REFERENCES stories(id) ON DELETE CASCADE,
 entry_id TEXT NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
 highlight INTEGER NOT NULL DEFAULT 0 CHECK(highlight IN (0,1)),
 PRIMARY KEY(story_id,entry_id)
);
CREATE INDEX entry_stories ON story_entries(entry_id,story_id);
CREATE TABLE person_audio(
 story_id TEXT NOT NULL, entry_id TEXT NOT NULL,
 asset_id TEXT NOT NULL REFERENCES media_assets(id) ON DELETE CASCADE,
 FOREIGN KEY(story_id,entry_id) REFERENCES story_entries(story_id,entry_id) ON DELETE CASCADE,
 PRIMARY KEY(story_id,asset_id)
);
CREATE INDEX voice_origin ON person_audio(asset_id);
CREATE TRIGGER validate_voice BEFORE INSERT ON person_audio
WHEN NOT EXISTS(SELECT 1 FROM media_assets m JOIN stories s ON s.id=NEW.story_id
 WHERE s.kind='person' AND m.id=NEW.asset_id AND m.kind='audio'
 AND m.entry_id=NEW.entry_id AND m.removed_at IS NULL)
BEGIN SELECT RAISE(ABORT,'invalid voice'); END;
CREATE VIEW suggested_entries AS SELECT * FROM public_entries e WHERE NOT EXISTS(
 SELECT 1 FROM story_entries l JOIN stories s ON s.id=l.story_id
 WHERE l.entry_id=e.id AND s.manual=1
);

CREATE TABLE capsules(
 id TEXT PRIMARY KEY NOT NULL,
 recipient TEXT NOT NULL, body TEXT NOT NULL, due_day INTEGER NOT NULL,
 updated_at INTEGER NOT NULL, sealed_at INTEGER, opened_at INTEGER, deleted_at INTEGER,
 reply_id TEXT REFERENCES entries(id) ON DELETE SET NULL,
 CHECK(opened_at IS NULL OR sealed_at IS NOT NULL),
 CHECK(reply_id IS NULL OR opened_at IS NOT NULL)
);
CREATE INDEX due_letters ON capsules(due_day) WHERE deleted_at IS NULL AND opened_at IS NULL AND sealed_at IS NOT NULL;
CREATE TABLE capsule_assets(
 id TEXT PRIMARY KEY NOT NULL,
 capsule_id TEXT NOT NULL REFERENCES capsules(id) ON DELETE CASCADE,
 position INTEGER NOT NULL,
 kind TEXT NOT NULL CHECK(kind IN ('photo','audio')),
 relative_path TEXT NOT NULL UNIQUE, byte_size INTEGER NOT NULL CHECK(byte_size>0),
 sha256 TEXT NOT NULL CHECK(length(sha256)=64 AND sha256 NOT GLOB '*[^0-9a-f]*'),
 duration_ms INTEGER, UNIQUE(capsule_id,position)
);
CREATE VIEW library_files AS
 SELECT id,relative_path,byte_size,sha256 FROM media_assets UNION ALL
 SELECT id,relative_path,byte_size,sha256 FROM capsule_assets;
CREATE TRIGGER capsule_path BEFORE INSERT ON capsule_assets
WHEN EXISTS(SELECT 1 FROM media_assets WHERE relative_path=NEW.relative_path)
 OR NOT EXISTS(SELECT 1 FROM capsules WHERE id=NEW.capsule_id AND sealed_at IS NULL AND deleted_at IS NULL)
BEGIN SELECT RAISE(ABORT,'invalid capsule asset'); END;
CREATE TRIGGER entry_path BEFORE INSERT ON media_assets
WHEN EXISTS(SELECT 1 FROM capsule_assets WHERE relative_path=NEW.relative_path)
BEGIN SELECT RAISE(ABORT,'duplicate file'); END;
CREATE TRIGGER seal_guard BEFORE UPDATE OF body,recipient,due_day,sealed_at ON capsules
WHEN OLD.sealed_at IS NOT NULL
BEGIN SELECT RAISE(ABORT,'sealed letter'); END;

${_changeTriggers('stories', 'story', 'id')}
${_changeTriggers('story_entries', 'story', 'story_id')}
${_changeTriggers('person_audio', 'story', 'story_id')}
${_changeTriggers('capsules', 'capsule', 'id')}
${_changeTriggers('capsule_assets', 'capsule', 'capsule_id')}
PRAGMA user_version=3;
COMMIT;
''';

String _changeTriggers(String table, String type, String key) => [
  for (final event in ['INSERT', 'UPDATE', 'DELETE'])
    '''CREATE TRIGGER ${table}_$event AFTER $event ON $table
 BEGIN
 INSERT INTO record_change VALUES ('$type',${event == 'DELETE' ? 'OLD' : 'NEW'}.$key,'${event == 'DELETE' && key == 'id' ? 'purge' : 'upsert'}');
 END;''',
].join('\n');
