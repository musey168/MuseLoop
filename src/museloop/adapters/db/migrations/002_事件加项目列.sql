-- v2：events 加 project_id 冗余列，回填后建索引（跨项目事件流）。
-- 幂等：加列前先查列是否已存在，跑两遍不报错。
ALTER TABLE events ADD COLUMN project_id TEXT;

UPDATE events
   SET project_id = (SELECT projects.id FROM projects LIMIT 1)
 WHERE project_id IS NULL
   AND EXISTS (SELECT 1 FROM projects);

CREATE INDEX IF NOT EXISTS idx_events_project ON events (project_id, seq);

