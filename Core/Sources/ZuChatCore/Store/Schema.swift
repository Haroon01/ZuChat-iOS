/// The same tables as version 38 of the Android app's database, so backups work in both directions
enum Schema {
    static let version = 38
    static let identity = "c62720caf1cc40c0fc96c34dbc048d0f"
    static let tables = [
        "ConversationEntity", "message_node", "conversation_folder", "memory_file", "memory_consolidation",
        "managed_files", "usage_record", "workspaces",
    ]

    static let sql = """
        PRAGMA user_version = \(version);
        CREATE TABLE IF NOT EXISTS room_master_table (id INTEGER PRIMARY KEY,identity_hash TEXT);
        INSERT OR REPLACE INTO room_master_table (id,identity_hash) VALUES(42, '\(identity)');
        CREATE TABLE IF NOT EXISTS `ConversationEntity` (
            `id` TEXT NOT NULL, `assistant_id` TEXT NOT NULL DEFAULT '0950e2dc-9bd5-4801-afa3-aa887aa36b4e',
            `title` TEXT NOT NULL, `nodes` TEXT NOT NULL, `create_at` INTEGER NOT NULL,
            `update_at` INTEGER NOT NULL, `suggestions` TEXT NOT NULL DEFAULT '[]',
            `is_pinned` INTEGER NOT NULL DEFAULT 0, `custom_system_prompt` TEXT NOT NULL DEFAULT '',
            `mode_injection_ids` TEXT NOT NULL DEFAULT '[]', `lorebook_ids` TEXT NOT NULL DEFAULT '[]',
            `workspace_cwd` TEXT NOT NULL DEFAULT '', `folder_id` TEXT NOT NULL DEFAULT '',
            `config` TEXT NOT NULL DEFAULT '', `preview` TEXT NOT NULL DEFAULT '', PRIMARY KEY(`id`)
        );
        CREATE TABLE IF NOT EXISTS `memory_file` (
            `assistant_id` TEXT NOT NULL, `path` TEXT NOT NULL, `content` TEXT NOT NULL,
            `updated_at` INTEGER NOT NULL, PRIMARY KEY(`assistant_id`, `path`)
        );
        CREATE TABLE IF NOT EXISTS `memory_consolidation` (
            `conversation_id` TEXT NOT NULL, `consolidated_at` INTEGER NOT NULL,
            PRIMARY KEY(`conversation_id`),
            FOREIGN KEY(`conversation_id`) REFERENCES `ConversationEntity`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE
        );
        CREATE TABLE IF NOT EXISTS `message_node` (
            `id` TEXT NOT NULL, `conversation_id` TEXT NOT NULL, `node_index` INTEGER NOT NULL,
            `messages` TEXT NOT NULL, `select_index` INTEGER NOT NULL, PRIMARY KEY(`id`),
            FOREIGN KEY(`conversation_id`) REFERENCES `ConversationEntity`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE
        );
        CREATE INDEX IF NOT EXISTS `index_message_node_conversation_id_node_index`
            ON `message_node` (`conversation_id`, `node_index`);
        CREATE TABLE IF NOT EXISTS `managed_files` (
            `id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, `folder` TEXT NOT NULL,
            `relative_path` TEXT NOT NULL, `display_name` TEXT NOT NULL, `mime_type` TEXT NOT NULL,
            `size_bytes` INTEGER NOT NULL, `created_at` INTEGER NOT NULL, `updated_at` INTEGER NOT NULL
        );
        CREATE UNIQUE INDEX IF NOT EXISTS `index_managed_files_relative_path`
            ON `managed_files` (`relative_path`);
        CREATE INDEX IF NOT EXISTS `index_managed_files_folder`
            ON `managed_files` (`folder`);
        CREATE TABLE IF NOT EXISTS `workspaces` (
            `id` TEXT NOT NULL, `name` TEXT NOT NULL, `root` TEXT NOT NULL, `shell_status` TEXT NOT NULL,
            `created_at` INTEGER NOT NULL, `updated_at` INTEGER NOT NULL, `last_access_at` INTEGER,
            `tool_approvals` TEXT NOT NULL DEFAULT '{}',
            `shell_compatibility_mode` INTEGER NOT NULL DEFAULT 0, `type` TEXT NOT NULL DEFAULT 'LOCAL',
            `ssh_config` TEXT, `storage_mounts` TEXT NOT NULL DEFAULT '[]', PRIMARY KEY(`id`)
        );
        CREATE UNIQUE INDEX IF NOT EXISTS `index_workspaces_root`
            ON `workspaces` (`root`);
        CREATE INDEX IF NOT EXISTS `index_workspaces_updated_at`
            ON `workspaces` (`updated_at`);
        CREATE TABLE IF NOT EXISTS `conversation_folder` (
            `id` TEXT NOT NULL, `assistant_id` TEXT NOT NULL, `name` TEXT NOT NULL,
            `sort_index` INTEGER NOT NULL DEFAULT 0, `create_at` INTEGER NOT NULL, PRIMARY KEY(`id`)
        );
        CREATE INDEX IF NOT EXISTS `index_conversation_folder_assistant_id`
            ON `conversation_folder` (`assistant_id`);
        CREATE TABLE IF NOT EXISTS `usage_record` (
            `id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, `created_at` INTEGER NOT NULL,
            `source` TEXT NOT NULL, `provider_id` TEXT, `model_id` TEXT, `model_name` TEXT,
            `assistant_id` TEXT, `conversation_id` TEXT, `prompt_tokens` INTEGER NOT NULL,
            `completion_tokens` INTEGER NOT NULL, `cached_tokens` INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS `index_usage_record_created_at`
            ON `usage_record` (`created_at`);
        """
}
