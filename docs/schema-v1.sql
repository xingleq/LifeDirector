-- Life Director 首版建库脚本。每次打开连接都要开启外键。
PRAGMA foreign_keys = ON;
BEGIN;

-- 首次建库时应用写入一行。library_id 与下方各实体 id 均由应用生成 UUID v4。
-- 迁移、恢复保留逻辑库标识，设备目录、导出进度和远端信息均不写入本表。
CREATE TABLE library_info (
    singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
    library_id TEXT NOT NULL CHECK (length(library_id) = 36)
);
CREATE TRIGGER library_info_immutable BEFORE UPDATE OF library_id ON library_info
WHEN NEW.library_id IS NOT OLD.library_id
BEGIN
    SELECT RAISE(ABORT, 'immutable library identity');
END;

CREATE TABLE categories (
    id TEXT PRIMARY KEY NOT NULL,
    name TEXT NOT NULL UNIQUE CHECK (length(trim(name)) > 0)
);

CREATE TABLE tags (
    id TEXT PRIMARY KEY NOT NULL,
    name TEXT NOT NULL UNIQUE CHECK (length(trim(name)) > 0)
);

-- 时间均为 UTC 毫秒。记录的本地日由发生时间和当时的 UTC 偏移共同确定。
CREATE TABLE entries (
    id TEXT PRIMARY KEY NOT NULL,
    occurred_at INTEGER NOT NULL,
    offset_minutes INTEGER NOT NULL CHECK (offset_minutes BETWEEN -840 AND 840),
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    title TEXT NOT NULL DEFAULT '',
    body TEXT NOT NULL DEFAULT '',
    category_id TEXT REFERENCES categories(id) ON DELETE SET NULL,
    deleted_at INTEGER
);
CREATE INDEX entries_timeline ON entries(deleted_at, occurred_at DESC, id DESC);
CREATE INDEX entries_category ON entries(category_id, deleted_at, occurred_at DESC, id DESC);

-- 新建草稿占用一个固定位置。编辑草稿各自归属于原记录，不参与变更统计。
CREATE TABLE text_drafts (
    slot TEXT PRIMARY KEY NOT NULL,
    entry_id TEXT UNIQUE REFERENCES entries(id) ON DELETE CASCADE,
    occurred_at INTEGER NOT NULL,
    offset_minutes INTEGER NOT NULL CHECK (offset_minutes BETWEEN -840 AND 840),
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    CHECK (slot = coalesce(entry_id, 'new'))
);

CREATE TABLE entry_tags (
    entry_id TEXT NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
    tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
    PRIMARY KEY (entry_id, tag_id)
);
CREATE INDEX entry_tags_reverse ON entry_tags(tag_id, entry_id);

-- 只登记已存入私有目录的原件。文件名由应用生成，缩略图按需重建。
CREATE TABLE media_assets (
    id TEXT PRIMARY KEY NOT NULL,
    entry_id TEXT NOT NULL REFERENCES entries(id) ON DELETE RESTRICT,
    kind TEXT NOT NULL CHECK (kind IN ('photo', 'video', 'audio')),
    relative_path TEXT NOT NULL UNIQUE,
    byte_size INTEGER NOT NULL CHECK (byte_size > 0),
    sha256 TEXT NOT NULL CHECK (length(sha256) = 64 AND sha256 NOT GLOB '*[^0-9a-f]*'),
    duration_ms INTEGER CHECK (duration_ms IS NULL OR duration_ms >= 0),
    captured_at INTEGER,
    added_at INTEGER NOT NULL,
    position INTEGER NOT NULL CHECK (position >= 0),
    removed_at INTEGER,
    UNIQUE (entry_id, position)
);
CREATE INDEX media_kind ON media_assets(entry_id, kind, removed_at);
-- 摘要仅用于查找相同内容的候选，允许同一文件出现在多条记录中。
CREATE INDEX media_content ON media_assets(sha256, byte_size);

-- 只保留每个对象最后一次变更。revision 是库内递增序号，可有间隔。
-- 附件、标签关联跟随所属记录。软删除仍可恢复，永久清除只留下标识。
-- UPSERT 使用本次分配的新序号。它和业务写入同事务提交或回滚。
CREATE TABLE local_changes (
    revision INTEGER PRIMARY KEY AUTOINCREMENT,
    entity_type TEXT NOT NULL CHECK (entity_type IN ('entry', 'category', 'tag')),
    entity_id TEXT NOT NULL,
    operation TEXT NOT NULL CHECK (operation IN ('upsert', 'purge')),
    UNIQUE (entity_type, entity_id)
);

-- 触发器共用的写入入口。用新分配的序号替换同一对象的旧版本。
CREATE VIEW record_change AS
SELECT entity_type, entity_id, operation FROM local_changes;

CREATE TRIGGER record_change_insert INSTEAD OF INSERT ON record_change
BEGIN
    INSERT INTO local_changes(entity_type, entity_id, operation)
    VALUES (NEW.entity_type, NEW.entity_id, NEW.operation)
    ON CONFLICT(entity_type, entity_id) DO UPDATE
    SET revision = excluded.revision, operation = excluded.operation;
END;

CREATE TRIGGER categories_immutable BEFORE UPDATE OF id ON categories
WHEN NEW.id IS NOT OLD.id
BEGIN
    SELECT RAISE(ABORT, 'immutable categories identity');
END;

CREATE TRIGGER categories_insert AFTER INSERT ON categories
BEGIN
    INSERT INTO record_change VALUES ('category', NEW.id, 'upsert');
END;

CREATE TRIGGER categories_update AFTER UPDATE OF name ON categories
BEGIN
    INSERT INTO record_change VALUES ('category', NEW.id, 'upsert');
END;

CREATE TRIGGER categories_delete AFTER DELETE ON categories
BEGIN
    INSERT INTO record_change VALUES ('category', OLD.id, 'purge');
END;

CREATE TRIGGER tags_immutable BEFORE UPDATE OF id ON tags
WHEN NEW.id IS NOT OLD.id
BEGIN
    SELECT RAISE(ABORT, 'immutable tags identity');
END;

CREATE TRIGGER tags_insert AFTER INSERT ON tags
BEGIN
    INSERT INTO record_change VALUES ('tag', NEW.id, 'upsert');
END;

CREATE TRIGGER tags_update AFTER UPDATE OF name ON tags
BEGIN
    INSERT INTO record_change VALUES ('tag', NEW.id, 'upsert');
END;

CREATE TRIGGER tags_delete AFTER DELETE ON tags
BEGIN
    INSERT INTO record_change VALUES ('tag', OLD.id, 'purge');
END;

CREATE TRIGGER entries_immutable BEFORE UPDATE OF id ON entries
WHEN NEW.id IS NOT OLD.id
BEGIN
    SELECT RAISE(ABORT, 'immutable entries identity');
END;

CREATE TRIGGER entries_insert AFTER INSERT ON entries
BEGIN
    INSERT INTO record_change VALUES ('entry', NEW.id, 'upsert');
END;

CREATE TRIGGER entries_update AFTER UPDATE OF occurred_at, offset_minutes, created_at, updated_at, title, body, category_id, deleted_at ON entries
BEGIN
    INSERT INTO record_change VALUES ('entry', NEW.id, 'upsert');
END;

CREATE TRIGGER entries_delete AFTER DELETE ON entries
BEGIN
    INSERT INTO record_change VALUES ('entry', OLD.id, 'purge');
END;

CREATE TRIGGER entry_tags_immutable BEFORE UPDATE OF entry_id, tag_id ON entry_tags
WHEN NEW.entry_id IS NOT OLD.entry_id
  OR NEW.tag_id IS NOT OLD.tag_id
BEGIN
    SELECT RAISE(ABORT, 'immutable entry_tags identity');
END;

CREATE TRIGGER entry_tags_insert AFTER INSERT ON entry_tags
BEGIN
    INSERT INTO record_change VALUES ('entry', NEW.entry_id, 'upsert');
END;

CREATE TRIGGER entry_tags_delete AFTER DELETE ON entry_tags
BEGIN
    INSERT INTO record_change VALUES ('entry', OLD.entry_id, 'upsert');
END;

CREATE TRIGGER media_assets_immutable BEFORE UPDATE OF id, entry_id, kind, relative_path, byte_size, sha256, added_at ON media_assets
WHEN NEW.id IS NOT OLD.id
  OR NEW.entry_id IS NOT OLD.entry_id
  OR NEW.kind IS NOT OLD.kind
  OR NEW.relative_path IS NOT OLD.relative_path
  OR NEW.byte_size IS NOT OLD.byte_size
  OR NEW.sha256 IS NOT OLD.sha256
  OR NEW.added_at IS NOT OLD.added_at
BEGIN
    SELECT RAISE(ABORT, 'immutable media_assets identity');
END;

CREATE TRIGGER media_assets_insert AFTER INSERT ON media_assets
BEGIN
    INSERT INTO record_change VALUES ('entry', NEW.entry_id, 'upsert');
END;

CREATE TRIGGER media_assets_update AFTER UPDATE OF position, removed_at, duration_ms, captured_at ON media_assets
BEGIN
    INSERT INTO record_change VALUES ('entry', NEW.entry_id, 'upsert');
END;

CREATE TRIGGER media_assets_delete AFTER DELETE ON media_assets
BEGIN
    INSERT INTO record_change VALUES ('entry', OLD.entry_id, 'upsert');
END;

PRAGMA user_version = 1;
COMMIT;
