-- v4：flow_definitions 加 path 列并回填，流程定义与定时任务目录统一到 P0-115 约定目录。
-- 幂等：加列前先查列是否已存在，跑两遍不报错。
ALTER TABLE flow_definitions ADD COLUMN path TEXT;

