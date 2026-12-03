-- Explicit welcome project for local installations. It does not require an
-- existing account: when `admin` exists it owns the project, otherwise the
-- project is ownerless and managed by platform administrators.
BEGIN;
INSERT OR IGNORE INTO projects (id,project_key,name,owner_user_id,payload,created_at,updated_at)
SELECT 'welcome','LOOP','LoopForge 体验项目',
       (SELECT id FROM users WHERE login_name='admin' LIMIT 1),
       json_set('{"id": "welcome", "key": "LOOP", "name": "LoopForge 体验项目", "description": "从创建需求、选择 LOOP 到查看运行与审批，体验完整交付流程。", "color": "#3867f4", "workflowId": "welcome-workflow", "clarification": {"enabled": false}, "createdAt": "2026-10-15T00:00:00Z", "updatedAt": "2026-10-15T00:00:00Z"}',
                 '$.ownerId', COALESCE((SELECT id FROM users WHERE login_name='admin' LIMIT 1), 0),
                 '$.members', CASE WHEN (SELECT id FROM users WHERE login_name='admin' LIMIT 1) IS NULL
                                   THEN json('[]')
                                   ELSE json(json_array(json_object('userId', (SELECT id FROM users WHERE login_name='admin' LIMIT 1), 'role', 'maintainer'))) END),
       CURRENT_TIMESTAMP, CURRENT_TIMESTAMP;
INSERT OR IGNORE INTO project_members (project_id,user_id,role,created_at)
SELECT 'welcome', id, 'maintainer', CURRENT_TIMESTAMP FROM users WHERE login_name='admin' LIMIT 1;
COMMIT;
