import { useCallback, useEffect, useRef, useState } from 'react'
import {
  ArrowUp,
  Download,
  Eye,
  EyeOff,
  File,
  FileText,
  Folder,
  FolderOpen,
  House,
  Link2,
  RefreshCw,
  Search,
  Upload,
} from 'lucide-react'
import { call, errorText } from './api'
import type { Listing } from './api'
import { bytes, clock, day, filtered, parentPath } from './format'
import { CopyButton, IconButton, Notice, Spinner, useLanguage, Wait } from './ui'

export function Files({
  session,
  demo,
  active,
  busy,
  onBusy,
}: {
  session: string
  demo: boolean
  active: boolean
  busy: boolean
  onBusy: (value: boolean) => void
}) {
  const { zh, t } = useLanguage()
  const [listing, setListing] = useState<Listing>()
  const [path, setPath] = useState('.')
  const [query, setQuery] = useState('')
  const [loading, setLoading] = useState(false)
  const [issue, setIssue] = useState('')
  const [info, setInfo] = useState('')
  const [failedRead, setFailedRead] = useState(false)
  const [hidden, setHidden] = useState(false)
  const search = useRef<HTMLInputElement>(null)
  const inProgress = useRef(false)
  const alive = useRef(true)
  const lastRequested = useRef('.')
  const read = useCallback(
    async (dir: string) => {
      if (inProgress.current || !alive.current) return
      inProgress.current = true
      lastRequested.current = dir
      setLoading(true)
      setIssue('')
      setFailedRead(false)
      try {
        const next = await call('Files', session, dir)
        if (!alive.current) return
        setListing(next)
        setPath(next.path)
      } catch (e) {
        if (alive.current) {
          setFailedRead(true)
          setIssue(errorText(e))
        }
      } finally {
        inProgress.current = false
        if (alive.current) setLoading(false)
      }
    },
    [session],
  )
  const reload = () => {
    if (!busy) void read(listing?.path || '.')
  }
  function go(dir: string) {
    if (busy || loading) return
    setQuery('')
    setInfo('')
    void read(dir)
  }
  useEffect(() => {
    alive.current = true
    void read('.')
    return () => {
      alive.current = false
    }
  }, [read])
  useEffect(() => {
    if (!active) return
    function handle(e: KeyboardEvent) {
      if (document.querySelector('dialog[open]')) return
      if (e.ctrlKey && e.key.toLowerCase() === 'f') {
        e.preventDefault()
        search.current?.select()
        return
      }
      if (e.ctrlKey && e.shiftKey && (e.code === 'Period' || e.key === '>')) {
        e.preventDefault()
        setHidden((h) => !h)
        return
      }
      if (e.ctrlKey && e.key.toLowerCase() === 'r') {
        e.preventDefault()
        reload()
        return
      }
      if (e.altKey && e.key === 'ArrowUp' && listing) {
        e.preventDefault()
        go(parentPath(listing.path))
      }
    }
    document.addEventListener('keydown', handle)
    return () => document.removeEventListener('keydown', handle)
  })
  async function transfer(direction: 'upload' | 'download', remote: string) {
    if (demo || !listing || inProgress.current || busy) return
    setIssue('')
    setFailedRead(false)
    setInfo('')
    onBusy(true)
    try {
      const dest = await call('Transfer', session, direction, remote)
      if (!dest || !alive.current) return
      setInfo((direction === 'upload' ? t('Uploaded to ', '已上传到 ') : t('Saved to ', '已保存至 ')) + dest)
      if (direction === 'upload') await read(listing.path)
    } catch (e) {
      if (alive.current) setIssue(errorText(e))
    } finally {
      if (alive.current) onBusy(false)
    }
  }
  const disabled = loading || busy
  const items = filtered(listing?.entries || [], query, hidden)
  const entries = listing?.entries || []
  const hiddenCount = entries.filter((entry) => entry.name.startsWith('.')).length
  return (
    <section className="files page-stack">
      <div className="page-title">
        <h1>{t('Files', '文件')}</h1>
        <div className="search">
          <Search />
          <input
            ref={search}
            type="search"
            value={query}
            placeholder={t('Filter files', '筛选文件') + '   Ctrl+F'}
            aria-label={t('Filter files', '筛选文件')}
            onChange={(e) => setQuery(e.target.value)}
          />
        </div>
        <button
          disabled={disabled || demo || !listing || path !== listing.path}
          title={demo ? t('Read-only demo', '演示为只读模式') : listing?.path}
          onClick={() => listing && void transfer('upload', listing.path)}
          className="primary"
        >
          <Upload />
          {t('Upload', '上传')}
        </button>
      </div>
      <div className="panel listing">
        <div className="filebar">
          <IconButton label={t('Home folder', '主目录')} disabled={disabled} onClick={() => go('.')}>
            <House />
          </IconButton>
          <IconButton
            label={t('Parent folder', '上级目录') + ' (Alt+↑)'}
            disabled={disabled || !listing || listing.path === '/'}
            onClick={() => listing && go(parentPath(listing.path))}
          >
            <ArrowUp />
          </IconButton>
          <form
            onSubmit={(e) => {
              e.preventDefault()
              go(path)
            }}
          >
            <FolderOpen />
            <input
              spellCheck={false}
              autoComplete="off"
              value={path}
              disabled={disabled}
              aria-label={t('Remote directory', '远程目录')}
              onChange={(e) => setPath(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Escape') setPath(listing?.path || '.')
              }}
            />
          </form>
          {listing && <CopyButton label={t('Copy current path', '复制当前路径')} value={listing.path} />}
          <IconButton
            label={
              (hidden ? t('Hide hidden files', '不显示隐藏文件') : t('Show hidden files', '显示隐藏文件')) +
              ' (Ctrl+Shift+.)'
            }
            aria-pressed={hidden}
            onClick={() => setHidden((v) => !v)}
          >
            {hidden ? <Eye /> : <EyeOff />}
          </IconButton>
          <IconButton
            label={t('Reload directory', '刷新目录') + ' (Ctrl+R)'}
            disabled={disabled}
            onClick={reload}
          >
            {loading ? <Spinner /> : <RefreshCw />}
          </IconButton>
        </div>
        {issue && (
          <Notice
            text={issue}
            retry={failedRead && !busy ? () => void read(lastRequested.current) : undefined}
          />
        )}
        {busy && (
          <div className="status-line" role="status">
            <Spinner />
            {t('Transferring one file…', '正在传输文件…')}
            <button className="compact" onClick={() => void call('CancelTransfer', session)}>
              {t('Cancel transfer', '取消传输')}
            </button>
          </div>
        )}
        {info && (
          <div className="status-line" role="status">
            <span>{info}</span>
          </div>
        )}
        {loading && !listing ? (
          <Wait />
        ) : (
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>{t('Name', '名称')}</th>
                  <th className="size">{t('Size', '大小')}</th>
                  <th className="modified">{t('Modified', '修改时间')}</th>
                  <th className="row-actions">{t('Actions', '操作')}</th>
                </tr>
              </thead>
              <tbody>
                {items.map((entry) => {
                  const folder = entry.kind === 'directory'
                  const regular = entry.kind === 'file'
                  const Icon = folder
                    ? Folder
                    : entry.kind === 'symbolicLink'
                      ? Link2
                      : /\.(md|txt|log|ya?ml|json|html|conf|ini)$/i.test(entry.name)
                        ? FileText
                        : File
                  return (
                    <tr key={entry.path}>
                      <td>
                        <div className="file-name">
                          <Icon className={folder ? 'blue' : ''} />
                          {folder ? (
                            <button
                              className="text-button truncate"
                              disabled={disabled}
                              title={entry.name}
                              onClick={() => go(entry.path)}
                            >
                              {entry.name}
                            </button>
                          ) : (
                            <bdi className="truncate" title={entry.name}>
                              {entry.name}
                            </bdi>
                          )}
                        </div>
                      </td>
                      <td className="size">{regular ? bytes(entry.size, true) : '—'}</td>
                      <td>
                        {day(entry.modifiedAt, zh)} {clock(entry.modifiedAt, true)}
                      </td>
                      <td>
                        <div className="actions">
                          <CopyButton
                            value={entry.path}
                            label={t('Copy path', '复制路径') + ' · ' + entry.name}
                          />
                          {regular && (
                            <IconButton
                              label={t('Download', '下载') + ' · ' + entry.name}
                              disabled={disabled || demo}
                              onClick={() => void transfer('download', entry.path)}
                            >
                              <Download />
                            </IconButton>
                          )}
                        </div>
                      </td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
            {items.length === 0 && !issue && (
              <p className="wait">
                {query
                  ? t('No matching files', '没有匹配的文件')
                  : t('This folder is empty.', '文件夹为空。')}
              </p>
            )}
          </div>
        )}
        <div className="listing-foot">
          <span>
            {items.length} {t('items', '项')}
            {!hidden &&
              hiddenCount > 0 &&
              t(' · ' + hiddenCount + ' hidden', ' · ' + hiddenCount + ' 项已隐藏')}
          </span>
          <span>
            {demo
              ? t('Read-only demo', '只读演示')
              : t('SFTP · Existing files are preserved', 'SFTP · 保留已有同名文件')}
          </span>
        </div>
      </div>
      {listing && path !== listing.path && (
        <p className="caption">
          {t('Press Enter to open the new path. Current directory', '回车进入新路径。当前显示')} ·{' '}
          {listing.path}
        </p>
      )}
    </section>
  )
}
