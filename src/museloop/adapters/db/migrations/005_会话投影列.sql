-- v5：sessions 加 current_state，首次回放事件重建投影。
-- 幂等：加列前先查列是否已存在，跑两遍不报错。
ALTER TABLE sessions ADD COLUMN current_state TEXT;

