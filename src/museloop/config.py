"""配置加载与校验（P0-100、P0-105、P0-108）。

这里是配置能力的公共门面：别的模块要读写配置、要列配置目录、要装配置档、
要管交给编程助手的环境变量，都从这里进。真正的实现落在 `adapters/config/` 里，
按分层规矩 `core` 不碰适配层，`cli` 与 `api` 都走这个门面。
"""

from __future__ import annotations

from museloop.adapters.config.catalog import (
    ConfigCatalog,
    ConfigItem,
    all_config_items,
    find_config_item,
)
from museloop.adapters.config.env import (
    EnvError,
    build_child_env,
    read_env,
    set_env,
    unset_env,
    write_env,
)
from museloop.adapters.config.profiles import (
    Profile,
    ProfileError,
    install_builtin_profile,
    install_profile,
    list_profiles,
)
from museloop.adapters.config.settings import (
    SettingsError,
    delete_setting,
    list_settings,
    read_preferences,
    read_setting,
    write_preferences,
    write_setting,
)
from museloop.adapters.config.store import (
    ConfigError,
    ConfigStore,
    config_availability,
    migrate_legacy_config,
    read_config,
    write_config,
)
from museloop.paths import (
    PathError,
    StatePaths,
    resolve_journal_dir,
    resolve_registry,
    resolve_state_root,
    state_paths,
)

__all__ = [
    "ConfigCatalog",
    "ConfigError",
    "ConfigItem",
    "ConfigStore",
    "EnvError",
    "PathError",
    "Profile",
    "ProfileError",
    "SettingsError",
    "StatePaths",
    "all_config_items",
    "build_child_env",
    "config_availability",
    "delete_setting",
    "find_config_item",
    "install_builtin_profile",
    "install_profile",
    "list_profiles",
    "list_settings",
    "migrate_legacy_config",
    "read_config",
    "read_env",
    "read_preferences",
    "read_setting",
    "resolve_journal_dir",
    "resolve_registry",
    "resolve_state_root",
    "set_env",
    "state_paths",
    "unset_env",
    "write_config",
    "write_env",
    "write_preferences",
    "write_setting",
]
