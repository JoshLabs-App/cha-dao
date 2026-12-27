-- 「查到」Cloudflare D1 外部 AI 两阶段提案收件箱（零 Supabase，100% Cloudflare 原生）
-- 服务端仅存储个人令牌的 SHA-256 哈希（owner_hash），不存明文令牌。
create table if not exists chadao_mcp_inbox (
  id text primary key,
  owner_hash text not null,
  kind text not null check (kind in ('plan', 'note', 'insight', 'chapter_fav')),
  title text not null,
  summary text not null default '',
  payload text not null default '{}',
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  source text not null default 'mcp',
  created_at text not null,
  resolved_at text
);

create index if not exists idx_chadao_mcp_inbox_owner_status
  on chadao_mcp_inbox (owner_hash, status, created_at desc);
