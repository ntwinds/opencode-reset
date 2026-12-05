const { DatabaseSync } = require("node:sqlite");

const path = process.argv[2];
if (!path) {
  console.error("usage: node clear-drafts-state.js <drafts.sqlite>");
  process.exit(2);
}

const LIMIT_RE = /free.?usage|provider\.free-limit|FreeUsageLimit|go-upsell/i;

function patchFollowup(value) {
  let data;
  try {
    data = JSON.parse(value);
  } catch {
    return null;
  }
  if (!data || typeof data !== "object") return null;
  let changed = false;

  if (data.failed && typeof data.failed === "object" && Object.keys(data.failed).length) {
    data.failed = {};
    changed = true;
  }

  if (data.items && typeof data.items === "object") {
    for (const [id, item] of Object.entries(data.items)) {
      if (LIMIT_RE.test(JSON.stringify(item))) {
        delete data.items[id];
        changed = true;
      }
    }
  }

  if (data.paused && typeof data.paused === "object") {
    for (const [id, paused] of Object.entries(data.paused)) {
      if (paused === true && LIMIT_RE.test(id)) {
        delete data.paused[id];
        changed = true;
      }
    }
  }

  return changed ? JSON.stringify(data) : null;
}

const db = new DatabaseSync(path);
let removed = 0;
let patched = 0;

const bannerDelete = db
  .prepare(
    `delete from state where
      key in ('free-limit', 'go-upsell')
      or lower(key) like '%free%limit%'
      or lower(key) like '%usage%upsell%'
      or lower(key) like '%upsell%'
      or lower(key) like '%quota%'
      or (lower(key) like '%limit%' and lower(cast(value as text)) like '%reset%')`,
  )
  .run();
removed += bannerDelete.changes;

const followups = db
  .prepare(`select rowid, value from state where key like '%followup%'`)
  .all();
const updateFollowup = db.prepare(
  `update state set value = ?, updated_at = ? where rowid = ?`,
);
const now = Date.now();
for (const row of followups) {
  const next = patchFollowup(row.value);
  if (next) {
    updateFollowup.run(next, now, row.rowid);
    patched += 1;
  }
}

try {
  const docs = db
    .prepare(
      `select key from document where lower(cast(value as text)) like '%provider.free-limit%'`,
    )
    .all();
  if (docs.length) {
    const delDoc = db.prepare(`delete from document where key = ?`);
    for (const row of docs) {
      delDoc.run(row.key);
      removed += 1;
    }
  }
} catch {
  /* document table optional */
}

console.log(
  "drafts: banner rows removed:",
  bannerDelete.changes,
  "followup patches:",
  patched,
  "extra doc keys:",
  Math.max(0, removed - bannerDelete.changes),
);