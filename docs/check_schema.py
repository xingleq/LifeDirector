"""开发前验证 SQLite 草案。只用内存数据库，不读写实际生活记录。"""

from pathlib import Path
import sqlite3
import unittest
from uuid import uuid4


class TimelineTest(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(":memory:")
        self.addCleanup(self.db.close)
        self.db.executescript(Path(__file__).with_name("schema-v1.sql").read_text("utf-8"))
        self.library_id = str(uuid4())
        self.db.execute("INSERT INTO library_info VALUES (1, ?)", (self.library_id,))
        # 实体用短 ID 方便阅读，实际建库由应用生成 UUID。
        self.db.executescript("""
            INSERT INTO categories VALUES ('g', '游戏');
            INSERT INTO tags VALUES ('t', '通关');
            INSERT INTO entries(id, occurred_at, offset_minutes, created_at, updated_at, category_id)
                VALUES ('game', 1000, 480, 1000, 1000, 'g');
            INSERT INTO entry_tags VALUES ('game', 't');
            INSERT INTO entries(id, occurred_at, offset_minutes, created_at, updated_at, body)
                VALUES ('film', 2000, 480, 2000, 2000, '电影散场了');
        """)
        self.attach('shot', 'game', 'photo', 0)
        self.db.commit()

    def attach(self, asset, entry, kind, position):
        self.db.execute("""
            INSERT INTO media_assets(id, entry_id, kind, relative_path, byte_size,
                                     sha256, added_at, position)
            VALUES (?, ?, ?, ?, 100, ?, 3000, ?)
        """, (asset, entry, kind, 'media/' + asset, 'a' * 64, position))

    def timeline(self):
        return self.db.execute("""
            SELECT id FROM entries WHERE deleted_at IS NULL
            ORDER BY occurred_at DESC, id DESC
        """).fetchall()

    def revision(self):
        return self.db.execute("SELECT max(revision) FROM local_changes").fetchone()[0]

    def changes_since(self, revision):
        return self.db.execute("""
            SELECT entity_type, entity_id, operation FROM local_changes
            WHERE revision > ? ORDER BY entity_type, entity_id
        """, (revision,)).fetchall()

    def test_append_keeps_one_card_in_original_position(self):
        with self.db:
            self.attach('voice', 'game', 'audio', 1)
            self.attach('clip', 'game', 'video', 2)
            self.db.execute("UPDATE entries SET updated_at=3000 WHERE id='game'")
        self.assertEqual(self.timeline(), [('film',), ('game',)])
        kinds = self.db.execute("""
            SELECT kind FROM media_assets WHERE entry_id='game' ORDER BY position
        """).fetchall()
        self.assertEqual(kinds, [('photo',), ('audio',), ('video',)])

    def test_failed_batch_rolls_back(self):
        before = self.revision()
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.attach('voice', 'game', 'audio', 1)
            self.attach('duplicate', 'game', 'video', 1)
        self.assertEqual(self.db.execute("SELECT id FROM media_assets").fetchall(), [('shot',)])
        self.assertEqual(self.changes_since(before), [])

    def test_no_orphans_or_accidental_hard_delete(self):
        with self.assertRaises(sqlite3.IntegrityError):
            self.attach('voice', 'missing', 'audio', 0)
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("DELETE FROM entries WHERE id='game'")

    def test_remove_organization_keeps_entry(self):
        before = self.revision()
        self.db.execute("DELETE FROM categories")
        self.assertEqual(self.changes_since(before), [
            ('category', 'g', 'purge'), ('entry', 'game', 'upsert'),
        ])
        before = self.revision()
        self.db.execute("DELETE FROM tags")
        self.assertEqual(self.changes_since(before), [
            ('entry', 'game', 'upsert'), ('tag', 't', 'purge'),
        ])
        self.assertEqual(self.db.execute("SELECT * FROM entry_tags").fetchall(), [])
        self.assertEqual(self.db.execute("SELECT category_id FROM entries WHERE id='game'").fetchone(), (None,))
        self.assertEqual(self.timeline(), [('film',), ('game',)])

    def test_restore_from_trash(self):
        before = self.revision()
        self.db.execute("UPDATE entries SET deleted_at=4000 WHERE id='game'")
        self.assertEqual(self.changes_since(before), [('entry', 'game', 'upsert')])
        self.assertEqual(self.timeline(), [('film',)])
        before = self.revision()
        self.db.execute("UPDATE entries SET deleted_at=NULL WHERE id='game'")
        self.assertEqual(self.changes_since(before), [('entry', 'game', 'upsert')])
        self.assertEqual(self.timeline(), [('film',), ('game',)])
        self.assertEqual(self.db.execute("SELECT id FROM media_assets").fetchall(), [('shot',)])

    def test_snapshot_has_own_boundary_and_preserves_identity(self):
        snapshot = sqlite3.connect(":memory:")
        self.addCleanup(snapshot.close)
        self.db.backup(snapshot)
        boundary = snapshot.execute("SELECT max(revision) FROM local_changes").fetchone()[0]
        self.assertEqual(snapshot.execute("SELECT library_id FROM library_info").fetchone(), (self.library_id,))
        # 即使导出期间手机时间回拨，后续修改依然能被发现。
        self.db.execute("UPDATE entries SET body='补写', updated_at=500 WHERE id='game'")
        self.assertEqual(self.changes_since(boundary), [('entry', 'game', 'upsert')])
        self.assertEqual(snapshot.execute("SELECT body FROM entries WHERE id='game'").fetchone(), ('',))
        self.assertEqual(snapshot.execute("PRAGMA integrity_check").fetchone(), ('ok',))
        self.assertEqual(snapshot.execute("PRAGMA foreign_key_check").fetchall(), [])

    def test_media_and_tag_changes_are_part_of_entry(self):
        boundary = self.revision()
        self.attach('voice', 'game', 'audio', 1)
        self.assertEqual(self.changes_since(boundary), [('entry', 'game', 'upsert')])
        for sql in (
            "UPDATE media_assets SET removed_at=5000 WHERE id='voice'",
            "UPDATE media_assets SET removed_at=NULL WHERE id='voice'",
            "UPDATE media_assets SET position=2 WHERE id='voice'",
            "DELETE FROM media_assets WHERE id='voice'",
            "DELETE FROM entry_tags WHERE entry_id='game'",
            "INSERT INTO entry_tags VALUES ('game','t')",
        ):
            with self.subTest(sql=sql):
                before = self.revision()
                self.db.execute(sql)
                self.assertEqual(self.changes_since(before), [('entry', 'game', 'upsert')])
        self.assertEqual(self.changes_since(boundary), [('entry', 'game', 'upsert')])

    def test_purge_survives_cascaded_tag_unlink(self):
        before = self.revision()
        with self.db:
            self.db.execute("DELETE FROM media_assets WHERE entry_id='game'")
            self.db.execute("DELETE FROM entries WHERE id='game'")
        self.assertEqual(self.changes_since(before), [('entry', 'game', 'purge')])
        self.assertEqual(self.db.execute("SELECT * FROM entry_tags").fetchall(), [])

    def test_rename_and_content_reuse(self):
        before = self.revision()
        self.db.execute("UPDATE categories SET name='单机游戏'")
        self.db.execute("UPDATE tags SET name='已通关'")
        self.assertEqual(self.changes_since(before), [
            ('category', 'g', 'upsert'), ('tag', 't', 'upsert'),
        ])
        self.attach('copy', 'film', 'photo', 0)
        self.assertEqual(self.db.execute("""
            SELECT count(*) FROM media_assets WHERE sha256=? AND byte_size=100
        """, ('a' * 64,)).fetchone(), (2,))

    def test_immutable_identity_and_original(self):
        before = self.revision()
        for sql in (
            f"UPDATE library_info SET library_id='{uuid4()}'",
            "UPDATE entries SET id='other' WHERE id='film'",
            "UPDATE media_assets SET entry_id='film'",
            "UPDATE media_assets SET relative_path='media/replaced'",
            "UPDATE media_assets SET byte_size=999",
            "UPDATE entry_tags SET entry_id='film'",
        ):
            with self.subTest(sql=sql), self.assertRaises(sqlite3.IntegrityError):
                self.db.execute(sql)
        self.assertEqual(self.changes_since(before), [])

    def test_bulk_changes_respect_snapshot_boundary(self):
        before = self.revision()
        self.db.execute("UPDATE entries SET title='同一批修改'")
        boundary = self.revision()
        self.assertEqual(self.changes_since(before), [
            ('entry', 'film', 'upsert'), ('entry', 'game', 'upsert'),
        ])
        self.attach('clip', 'game', 'video', 1)
        # 再次变动的对象只保留最新版本。
        self.assertEqual(self.changes_since(before), [
            ('entry', 'film', 'upsert'), ('entry', 'game', 'upsert'),
        ])
        self.assertEqual(self.changes_since(boundary), [('entry', 'game', 'upsert')])


if __name__ == "__main__":
    unittest.main()
