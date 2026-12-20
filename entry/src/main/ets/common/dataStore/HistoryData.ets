import { relationalStore } from '@kit.ArkData'

const STORE_CONFIG: relationalStore.StoreConfig = {
  name: 'RdbViewHistory.db',
  securityLevel: relationalStore.SecurityLevel.S2
}
const tableNamePrefix = 'ViewHistory'
let dbEngine: relationalStore.RdbStore | undefined = undefined
const MAX_HISTORY_ITEM = 2000


enum COLUMN {
  thread_id = 'thread_id',
  pid = 'pid',
  page = 'page',
  item_index = 'item_index',
  part_index = 'part_index', // -1 表示整楼，否则 item_offset 相对于该段顶部
  item_offset = 'item_offset',
  outer_offset = 'outer_offset',
  date = 'date',
  reply = 'reply',
  title = 'title'
}

let CURR_USER = '' // 未登录时

function tableNameForUser(uid = CURR_USER) {
  return `${tableNamePrefix}_${uid}`
}

function createTableSQL(uid = CURR_USER) {
  return [`
  CREATE TABLE IF NOT EXISTS ${tableNameForUser(uid)} (
      ${COLUMN.thread_id} INTEGER PRIMARY KEY,
      ${COLUMN.title} TEXT,
      ${COLUMN.pid} INTEGER,
      ${COLUMN.page} INTEGER,
      ${COLUMN.item_index} INTEGER DEFAULT 0,
      ${COLUMN.part_index} INTEGER DEFAULT -1,
      ${COLUMN.item_offset} REAL DEFAULT 0,
      ${COLUMN.outer_offset} REAL DEFAULT 0,
      ${COLUMN.date} INTEGER,
      ${COLUMN.reply} INTEGER
  )`, `
  CREATE INDEX IF NOT EXISTS idx_${tableNameForUser(uid)}_date ON ${tableNameForUser(uid)}(${COLUMN.date})`]
}

let dbInitFinished: () => void = () => {
}
let dbInitPromise: Promise<void> = new Promise(resolve => dbInitFinished = resolve)

export function HistoryDbInit(context: Context) {
  if (dbEngine == undefined) {
    relationalStore.getRdbStore(context, STORE_CONFIG, (err, store) => {
      if (err) {
        console.error(`Failed to get RdbStore. Code:${err.code}, message:${err.message}`)
        return
      }
      console.info('Succeeded in getting RdbStore.')
      if (store.version === 0) {
        store.version = 1
      }
      dbEngine = store
      dbInitFinished()
    })
  }
}

async function ensureHistoryTable(uid = CURR_USER) {
  await dbInitPromise
  try {
    for (const sql of createTableSQL(uid)) {
      await dbEngine?.executeSql(sql)
    }
    const table = tableNameForUser(uid)
    const columns = await dbEngine!.querySql(`SELECT * FROM ${table} LIMIT 0`)
    const names = columns.columnNames
    columns.close()
    for (const column of [COLUMN.item_index, COLUMN.part_index, COLUMN.item_offset, COLUMN.outer_offset]) {
      if (!names.includes(column)) {
        const type = column == COLUMN.item_index || column == COLUMN.part_index ? 'INTEGER' : 'REAL'
        await dbEngine!.executeSql(`ALTER TABLE ${table} ADD COLUMN ${column} ${type} DEFAULT ${column == COLUMN.part_index ? -1 : 0}`)
      }
    }
  } catch (err) {
    console.error(`Failed to create table. Code:${err.code}, message:${err.message}`);
  }
}

export async function HistoryDbSetUser(uid: string = '') {
  await dbInitPromise
  await FlushThreadViewHistory()
  await ensureHistoryTable(uid)
  CURR_USER = uid
}

export interface ViewHistoryItem {
  [COLUMN.thread_id]: number,
  [COLUMN.title]: string,
  [COLUMN.pid]: number,
  [COLUMN.date]: number,
  [COLUMN.reply]: number,
  [COLUMN.item_index]?: number,
  [COLUMN.part_index]?: number,
  [COLUMN.item_offset]?: number,
  [COLUMN.outer_offset]?: number,
  [COLUMN.page]: number
}

async function insertViewHistory(history: ViewHistoryItem, uid = CURR_USER) {
  await dbInitPromise
  if (!dbEngine) {
    return
  }
  const row: relationalStore.ValuesBucket = {
    [COLUMN.thread_id]: history.thread_id,
    [COLUMN.title]: history.title,
    [COLUMN.pid]: history.pid,
    [COLUMN.date]: history.date,
    [COLUMN.reply]: history.reply,
    [COLUMN.item_index]: history.item_index ?? 0,
    [COLUMN.part_index]: history.part_index ?? -1,
    [COLUMN.item_offset]: history.item_offset ?? 0,
    [COLUMN.outer_offset]: history.outer_offset ?? 0,
    [COLUMN.page]: history.page
  }
  await dbEngine.insert(tableNameForUser(uid), row, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE)
}

function resultSetToViewHistory(resultSet: relationalStore.ResultSet) {
  const thread_id = resultSet.getLong(resultSet.getColumnIndex(COLUMN.thread_id))
  const title = resultSet.getString(resultSet.getColumnIndex(COLUMN.title))
  const pid = resultSet.getLong(resultSet.getColumnIndex(COLUMN.pid))
  const date = resultSet.getLong(resultSet.getColumnIndex(COLUMN.date))
  const reply = resultSet.getLong(resultSet.getColumnIndex(COLUMN.reply))
  const page = resultSet.getLong(resultSet.getColumnIndex(COLUMN.page))
  const history: ViewHistoryItem = {
    thread_id: thread_id,
    title: title,
    pid: pid,
    date: date,
    reply: reply,
    item_index: resultSet.getLong(resultSet.getColumnIndex(COLUMN.item_index)),
    part_index: resultSet.getLong(resultSet.getColumnIndex(COLUMN.part_index)),
    item_offset: resultSet.getDouble(resultSet.getColumnIndex(COLUMN.item_offset)),
    outer_offset: resultSet.getDouble(resultSet.getColumnIndex(COLUMN.outer_offset)),
    page: page
  }
  return history
}

export async function QuerySingleViewHistory(thread_id: string) {
  const uid = CURR_USER
  await dbInitPromise
  const pending = pendingWrites.get(historyKey(uid, Number(thread_id)))
  if (pending) {
    return pending.item
  }
  const predicates = new relationalStore.RdbPredicates(tableNameForUser(uid))
  predicates.equalTo(COLUMN.thread_id, thread_id)
  const resultSet = await dbEngine!.query(predicates)
  try {
    return resultSet.goToNextRow() ? resultSetToViewHistory(resultSet) : undefined
  } finally {
    resultSet.close()
  }
}

export async function QueryViewHistory(offset = 0, limit = 100, keyword = '') {
  await dbInitPromise
  await FlushThreadViewHistory()
  try {
    await dbEngine!.executeSql(`
    DELETE FROM ${tableNameForUser()} WHERE ${COLUMN.thread_id} NOT IN (
    SELECT ${COLUMN.thread_id} FROM ${tableNameForUser()} ORDER BY ${COLUMN.date} DESC LIMIT ${MAX_HISTORY_ITEM});`)
    const predicates = new relationalStore.RdbPredicates(tableNameForUser())
    if (keyword.length > 0) {
      predicates.like(COLUMN.title, `%${keyword}%`)
    }
    predicates.orderByDesc(COLUMN.date)
      .offsetAs(offset)
      .limitAs(limit)
    const resultSet =
      await dbEngine!.query(predicates)
    const history: ViewHistoryItem[] = []
    while (resultSet.goToNextRow()) {
      history.push(resultSetToViewHistory(resultSet))
    }
    resultSet.close()
    return history
  } catch (err) {
    console.log(err)
  }
  return []
}

export async function ExportViewHistory(uid: string): Promise<ViewHistoryItem[]> {
  await ensureHistoryTable(uid)
  await FlushThreadViewHistory()
  try {
    const predicates = new relationalStore.RdbPredicates(tableNameForUser(uid))
      .orderByDesc(COLUMN.date)
      .limitAs(MAX_HISTORY_ITEM)
    const resultSet =
      await dbEngine!.query(predicates)
    const history: ViewHistoryItem[] = []
    while (resultSet.goToNextRow()) {
      history.push(resultSetToViewHistory(resultSet))
    }
    resultSet.close()
    return history
  } catch (err) {
    console.log(err)
  }
  return []
}

export async function RestoreViewHistory(uid: string, history: ViewHistoryItem[]) {
  await ensureHistoryTable(uid)
  await clearThreadViewHistory(uid)
  const limited = history.slice(0, MAX_HISTORY_ITEM)
  for (const item of limited) {
    await insertViewHistory(item, uid)
  }
}

export type ThreadReplyHistoryItem = Record<string, number>

export async function QueryThreadReplyCount(thread_id: number[]) {
  await dbInitPromise
  const uid = CURR_USER
  const predicates = new relationalStore.RdbPredicates(tableNameForUser(uid))
  predicates.in(COLUMN.thread_id, thread_id)
  const resultSet = await dbEngine!.query(predicates, [COLUMN.thread_id, COLUMN.reply])
  const replyItems: ThreadReplyHistoryItem = {}
  while (resultSet.goToNextRow()) {
    const thread_id = resultSet.getString(resultSet.getColumnIndex(COLUMN.thread_id))
    const reply = resultSet.getLong(resultSet.getColumnIndex(COLUMN.reply))
    replyItems[thread_id] = reply
  }
  resultSet.close()
  thread_id.forEach(tid => {
    const pending = pendingWrites.get(historyKey(uid, tid))
    if (pending) {
      replyItems[String(tid)] = pending.item.reply
    }
  })
  return replyItems
}

export async function clearThreadViewHistory(uid: string) {
  pendingWrites.forEach((pending, key) => {
    if (pending.uid == uid) {
      pendingWrites.delete(key)
    }
  })
  await dbInitPromise
  await writeChain
  try {
    await dbEngine!.delete(new relationalStore.RdbPredicates(tableNameForUser(uid)).isNotNull(COLUMN.date))
  } catch (err) {
    console.error(`Clear ThreadViewHistorye failed. Code:${err.code}, message:${err.message}`)
  }
}

interface PendingWrite {
  uid: string
  item: ViewHistoryItem
}

const pendingWrites: Map<string, PendingWrite> = new Map()
let writeChain: Promise<void> = Promise.resolve()
let flushTimer: number | undefined = undefined

function historyKey(uid: string, tid: number): string {
  return `${uid}:${tid}`
}

export function RecordThreadViewHistory(item: ViewHistoryItem, uid: string): void {
  if (uid != CURR_USER || !(item.thread_id > 0 && item.pid > 0 && item.page > 0 && item.reply > 0)) {
    return
  }
  pendingWrites.set(historyKey(uid, item.thread_id), { uid, item })
  if (flushTimer === undefined) {
    flushTimer = setTimeout((): void => {
      FlushThreadViewHistory()
    }, 1000)
  }
}

export function FlushThreadViewHistory(): Promise<void> {
  clearTimeout(flushTimer)
  flushTimer = undefined
  if (pendingWrites.size == 0) {
    return writeChain
  }
  writeChain = writeChain.then(async (): Promise<void> => {
    const keys = Array.from(pendingWrites.keys())
    for (const key of keys) {
      const pending = pendingWrites.get(key)
      if (!pending) {
        continue
      }
      try {
        await insertViewHistory(pending.item, pending.uid)
        if (pendingWrites.get(key) === pending) {
          pendingWrites.delete(key)
        }
      } catch (err) {
        console.error(`History write failed: ${err.code} ${err.message}`)
      }
    }
  })
  return writeChain
}
