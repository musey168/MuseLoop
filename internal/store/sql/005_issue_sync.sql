-- 同步基线：记录上次从任务源拉到的字段值，用来识别「本地已改字段」。
-- 重复同步时，本地值若不等于基线（说明本地改过），就保留本地，不被远端覆盖。
ALTER TABLE issues ADD COLUMN sync_baseline TEXT NOT NULL DEFAULT '{}';
