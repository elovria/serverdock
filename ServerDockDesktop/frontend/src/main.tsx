import { lazy, Suspense, useEffect, useRef, useState } from 'react'
import { createRoot } from 'react-dom/client'
import {
  Activity,
  ArrowLeftRight,
  ChartNoAxesCombined,
  ChevronsUpDown,
  FolderOpen,
  LayoutDashboard,
  Monitor,
  Moon,
  PanelLeft,
  Plus,
  Server as Host,
  Settings,
  Settings2,
  SquareTerminal,
  Sun,
} from 'lucide-react'
import { call, errorText } from './api'
import type { Overview, Server } from './api'
import { Dashboard } from './Dashboard'
import type { MonitorPage } from './Dashboard'
import { Files } from './Files'
import { Inventory } from './Inventory'
import { Editor, Servers } from './Servers'
import { Dialog, IconButton, Language, Notice, Spinner, useLanguage, usePreference, Wait } from './ui'
import './style.css'

const Terminal = lazy(() => import('./Terminal'))
type Page = MonitorPage | 'files' | 'terminal' | 'services' | 'processes' | 'servers'
type Modal =
  | { type: 'editor'; server?: Server }
  | { type: 'remove'; server: Server }
  | { type: 'settings' }
  | { type: 'switch'; action: () => void }
type Selection = { info: Overview; server?: Server; session: string }
const speeds = ['0', '5', '15', '30', '60'] as const

function Start({ add, demo }: { add: () => void; demo: () => void }) {
  const { t } = useLanguage()
  return (
    <div className="start">
      <img src="/icon.png" alt="" width={68} height={68} />
      <h1>{t('Connect your first server', '连接第一台服务器')}</h1>
      <p>
        {t(
          'Monitor Linux resources, open an SSH terminal and transfer files. Nothing to install on the server.',
          '通过 SSH 监控 Linux 资源、使用终端和传输文件。服务器无需安装额外程序。',
        )}
      </p>
      <div className="actions">
        <button className="primary" onClick={add}>
          <Plus />
          {t('Add server', '添加服务器')}
        </button>
        <button onClick={demo}>{t('Explore demo', '体验演示')}</button>
      </div>
    </div>
  )
}

function App({ setLanguage }: { setLanguage: (lang: 'zh' | 'en') => void }) {
  const { zh, t } = useLanguage()
  const [theme, setTheme] = usePreference('theme', ['system', 'light', 'dark'] as const, 'system')
  const [speed, setSpeed] = usePreference('interval', speeds, '5')
  const [collapsed, setCollapsed] = useState(() => matchMedia('(max-width:919px)').matches)
  useEffect(() => {
    const sizing = matchMedia('(max-width:919px)')
    const fit = () => setCollapsed(sizing.matches)
    sizing.addEventListener('change', fit)
    return () => sizing.removeEventListener('change', fit)
  }, [])
  const [selection, setSelection] = useState<Selection>()
  const [page, setPage] = useState<Page>('overview')
  const [modal, setModal] = useState<Modal>()
  const [issue, setIssue] = useState('')
  const [loading, setLoading] = useState(true)
  const [filesOpen, setFilesOpen] = useState(false)
  const [shellOpen, setShellOpen] = useState(false)
  const [connected, setConnected] = useState(false)
  const [transferring, setTransferring] = useState(false)
  const pending = useRef(false)
  const scroller = useRef<HTMLElement>(null)
  const { info, server, session } = selection || {}
  const demo = !!info?.demo
  useEffect(() => {
    document.documentElement.lang = zh ? 'zh-CN' : 'en'
  }, [zh])
  useEffect(() => {
    const preference = matchMedia('(prefers-color-scheme: dark)')
    const apply = () => {
      document.documentElement.dataset.theme =
        theme === 'system' ? (preference.matches ? 'dark' : 'light') : theme
    }
    apply()
    preference.addEventListener('change', apply)
    return () => preference.removeEventListener('change', apply)
  }, [theme])
  useEffect(() => {
    scroller.current?.scrollTo(0, 0)
  }, [session, page])
  const groups = [
    [
      { id: 'overview', icon: LayoutDashboard, label: t('Overview', '总览') },
      { id: 'network', icon: ArrowLeftRight, label: t('Network', '网络') },
      { id: 'traffic', icon: ChartNoAxesCombined, label: t('Monthly transfer', '月度流量') },
    ],
    [
      { id: 'files', icon: FolderOpen, label: t('Files', '文件') },
      { id: 'terminal', icon: SquareTerminal, label: t('Terminal', '终端') },
      { id: 'services', icon: Settings2, label: t('Services', '服务') },
      { id: 'processes', icon: Activity, label: t('Processes', '进程') },
    ],
  ] as const
  const title = groups.flat().find((i) => i.id === page)?.label ?? t('Servers', '服务器')
  function navigate(next: Page) {
    if (next === 'files') setFilesOpen(true)
    if (next === 'terminal') setShellOpen(true)
    setPage(next)
  }
  async function load(id?: string, changeDemo?: boolean, warning = '') {
    if (pending.current) return
    pending.current = true
    setLoading(true)
    setIssue('')
    setModal(undefined)
    try {
      if (changeDemo !== undefined) await call('SetDemo', changeDemo)
      const data = await call('Overview')
      const chosen = data.servers.find((item) => item.id === id) || data.servers[0]
      const key = chosen ? await call('Select', chosen.id, chosen.revision) : ''
      setSelection({ info: data, server: chosen, session: key })
      setConnected(false)
      setFilesOpen(false)
      setShellOpen(false)
      setTransferring(false)
      setPage('overview')
      if (warning) setIssue(warning)
    } catch (e) {
      setSelection(undefined)
      setIssue(errorText(e))
    } finally {
      pending.current = false
      setLoading(false)
    }
  }
  useEffect(() => {
    void load()
  }, [])
  function confirmSwitch(fn: () => void) {
    if (transferring) {
      setIssue(t('Finish or cancel the file transfer before switching.', '请先完成或取消文件传输。'))
      return
    }
    if (connected) {
      setModal({ type: 'switch', action: fn })
      return
    }
    fn()
  }
  function choose(next: Server) {
    if (next.id === server?.id) {
      navigate('overview')
      return
    }
    confirmSwitch(() => void load(next.id))
  }
  function edit(s?: Server) {
    confirmSwitch(() => setModal({ type: 'editor', server: s }))
  }
  function add() {
    edit()
  }
  function toggleDemo() {
    confirmSwitch(() => void load(undefined, !demo))
  }
  function close() {
    setModal(undefined)
  }
  function settings() {
    setModal({ type: 'settings' })
  }
  function language() {
    setLanguage(zh ? 'en' : 'zh')
  }
  function appearance() {
    const dark =
      theme === 'dark' || (theme === 'system' && window.matchMedia('(prefers-color-scheme: dark)').matches)
    setTheme(dark ? 'light' : 'dark')
  }
  async function remove(s: Server) {
    close()
    try {
      await call('Remove', s.id, s.revision)
      await load(server?.id)
    } catch (e) {
      await load(server?.id, undefined, errorText(e))
    }
  }
  useEffect(() => {
    const keys = (event: KeyboardEvent) => {
      if (!event.ctrlKey) return
      if (modal) {
        if (event.key.toLowerCase() === 'r') event.preventDefault()
        return
      }
      switch (event.key.toLowerCase()) {
        case 'n':
          event.preventDefault()
          if (!demo) add()
          break
        case ',':
          event.preventDefault()
          settings()
          break
        case 'r':
          if (!['overview', 'network', 'traffic', 'files', 'processes', 'services'].includes(page))
            event.preventDefault()
          break
      }
    }
    document.addEventListener('keydown', keys)
    return () => document.removeEventListener('keydown', keys)
  })
  const demoText = demo ? t('Exit demo', '退出演示') : t('Explore offline demo', '体验离线演示')
  const monitor = page === 'overview' || page === 'network' || page === 'traffic'
  return (
    <div className={'app' + (collapsed ? ' collapsed' : '')}>
      <aside>
        <div className="brand">
          <img src="/icon.png" alt="" width={31} height={31} />
          <strong>ServerDock</strong>
        </div>
        {server && info && (
          <div className="host-picker" title={server.name}>
            <Host />
            <span>
              <b className="truncate">{server.name}</b>
              <small className="truncate">{server.host}</small>
            </span>
            <ChevronsUpDown />
            <select
              disabled={loading || transferring}
              value={server.id}
              aria-label={t('Switch server', '切换服务器')}
              onChange={(e) => {
                const s = info.servers.find((item) => item.id === e.target.value)
                if (s) choose(s)
              }}
            >
              {info.servers.map((s) => (
                <option key={s.id} value={s.id}>
                  {s.name} · {s.host}
                </option>
              ))}
            </select>
          </div>
        )}
        <nav>
          {groups.map((group, index) => (
            <div className="nav-group" key={index}>
              {group.map(({ id, icon: Icon, label }) => (
                <button
                  title={label}
                  aria-label={label}
                  disabled={!server}
                  key={id}
                  aria-current={page === id ? 'page' : undefined}
                  onClick={() => navigate(id)}
                >
                  <Icon />
                  <span>{label}</span>
                  {id === 'terminal' && connected && <i />}
                  {id === 'files' && transferring && <Spinner />}
                </button>
              ))}
            </div>
          ))}
          <div className="nav-group">
            <button
              disabled={!info}
              title={t('Servers', '服务器')}
              aria-label={t('Servers', '服务器')}
              aria-current={page === 'servers' ? 'page' : undefined}
              onClick={() => navigate('servers')}
            >
              <Host />
              <span>{t('Servers', '服务器')}</span>
            </button>
            <button
              title={t('Settings', '设置') + ' (Ctrl+,)'}
              aria-label={t('Settings', '设置')}
              onClick={settings}
            >
              <Settings />
              <span>{t('Settings', '设置')}</span>
            </button>
          </div>
        </nav>
        <div className="side-foot">
          {demo ? (
            info?.isolated ? (
              <div className="offline">
                <Monitor />
                <span>{t('Offline demo', '离线演示')}</span>
              </div>
            ) : (
              <button onClick={toggleDemo}>
                <Monitor />
                <span>{demoText}</span>
              </button>
            )
          ) : (
            <button title={t('Add server', '添加服务器') + ' (Ctrl+N)'} disabled={loading} onClick={add}>
              <Plus />
              <span>{t('Add server', '添加服务器')}</span>
            </button>
          )}
        </div>
      </aside>
      <main>
        <header>
          <IconButton label={t('Toggle sidebar', '切换侧边栏')} onClick={() => setCollapsed((v) => !v)}>
            <PanelLeft />
          </IconButton>
          <b>{title}</b>
          {server && (
            <>
              <span className="separator">/</span>
              <span className="truncate">{server.name}</span>
            </>
          )}
          <div className="actions">
            <button className="language" onClick={language} title={zh ? 'English' : '简体中文'}>
              {zh ? 'EN' : '中文'}
            </button>
            <IconButton label={t('Switch appearance', '切换外观')} onClick={appearance}>
              <Sun className="sun" />
              <Moon className="moon" />
            </IconButton>
          </div>
        </header>
        <section className="scroll-area" ref={scroller}>
          {issue && (
            <Notice text={issue} retry={!info ? () => void load() : undefined}>
              <button className="compact" onClick={() => setIssue('')}>
                {t('Dismiss', '关闭')}
              </button>
            </Notice>
          )}
          {loading ? (
            <Wait />
          ) : (
            info &&
            (!server || !session ? (
              <Start add={add} demo={toggleDemo} />
            ) : (
              <div className="workspace" key={session}>
                <div hidden={!monitor}>
                  <Dashboard
                    active={monitor && !modal}
                    session={session}
                    server={server}
                    demo={demo}
                    page={monitor ? page : 'overview'}
                    interval={speed}
                    setInterval={(v) => setSpeed(v as typeof speed)}
                    edit={() => edit(server)}
                    navigate={navigate}
                  />
                </div>
                {filesOpen && (
                  <div className="view" hidden={page !== 'files'}>
                    <Files
                      active={page === 'files'}
                      busy={transferring}
                      onBusy={setTransferring}
                      session={session}
                      demo={demo}
                    />
                  </div>
                )}
                {shellOpen && (
                  <div className="view" hidden={page !== 'terminal'}>
                    <Suspense fallback={<Wait />}>
                      <Terminal
                        session={session}
                        server={server}
                        visible={page === 'terminal'}
                        demo={demo}
                        onConnection={setConnected}
                      />
                    </Suspense>
                  </div>
                )}
                {(page === 'services' || page === 'processes') && (
                  <Inventory session={session} kind={page} key={page} />
                )}
                {page === 'servers' && (
                  <Servers
                    info={info}
                    selected={server}
                    select={choose}
                    add={add}
                    edit={edit}
                    remove={(s) => confirmSwitch(() => setModal({ type: 'remove', server: s }))}
                  />
                )}
              </div>
            ))
          )}
        </section>
      </main>
      {modal?.type === 'editor' && (
        <Editor
          existing={modal.server}
          close={close}
          saved={(s, warning) => void load(s.id, undefined, warning)}
        />
      )}
      {modal?.type === 'switch' && (
        <Dialog title={t('Close the SSH session?', '结束 SSH 会话？')} onClose={close}>
          <div className="dialog-body">
            <p>
              {t(
                'Changing profiles may interrupt commands running in the terminal.',
                '切换或编辑配置会中断当前终端中正在运行的命令。',
              )}
            </p>
          </div>
          <div className="dialog-actions">
            <button onClick={close}>{t('Cancel', '取消')}</button>
            <button
              className="primary"
              onClick={() => {
                close()
                modal.action()
              }}
            >
              {t('Continue', '继续')}
            </button>
          </div>
        </Dialog>
      )}
      {modal?.type === 'remove' && (
        <Dialog title={t('Remove server?', '移除服务器？')} onClose={close}>
          <div className="dialog-body">
            <p>
              <b>{modal.server.name}</b> · {modal.server.host}
            </p>
            <p>
              {t(
                'Removes this local profile, its saved secrets and monitoring history. The remote server and local private key file are untouched.',
                '将删除本机配置、已保存的凭据和监控历史。远程服务器和本机私钥文件会保留。',
              )}
            </p>
          </div>
          <div className="dialog-actions">
            <button onClick={close}>{t('Cancel', '取消')}</button>
            <button className="danger" onClick={() => void remove(modal.server)}>
              {t('Remove', '移除')}
            </button>
          </div>
        </Dialog>
      )}
      {modal?.type === 'settings' && (
        <Dialog title={t('Settings', '设置')} onClose={close}>
          <div className="dialog-body settings">
            <label>
              {t('Language', '语言')}
              <select value={zh ? 'zh' : 'en'} onChange={(e) => setLanguage(e.target.value as 'zh' | 'en')}>
                <option value="zh">简体中文</option>
                <option value="en">English</option>
              </select>
            </label>
            <label>
              {t('Appearance', '外观')}
              <select value={theme} onChange={(e) => setTheme(e.target.value as typeof theme)}>
                <option value="system">{t('Use system setting', '跟随系统')}</option>
                <option value="light">{t('Light', '浅色')}</option>
                <option value="dark">{t('Dark', '深色')}</option>
              </select>
            </label>
            <label>
              {t('Refresh interval', '刷新间隔')}
              <select value={speed} onChange={(e) => setSpeed(e.target.value as typeof speed)}>
                {speeds.map((n) => (
                  <option value={n} key={n}>
                    {n === '0' ? t('Manual', '手动') : n + ' ' + t('sec', '秒')}
                  </option>
                ))}
              </select>
            </label>
            <p className="caption">
              {t(
                'While Overview or Network is open, one reading per minute is saved locally for 30 days. The CLI reads live data.',
                '打开总览或网络时，每分钟在本机保留一次采样，最长 30 天。CLI 直接查询实时数据。',
              )}
            </p>
            {info && !info.isolated && <button onClick={toggleDemo}>{demoText}</button>}
            {info && (
              <p className="caption">
                ServerDock {info.version} · {info.platform} / {info.architecture}
              </p>
            )}
          </div>
          <div className="dialog-actions">
            <button className="primary" onClick={close}>
              {t('Done', '完成')}
            </button>
          </div>
        </Dialog>
      )}
    </div>
  )
}

function Root() {
  const [language, setLanguage] = usePreference(
    'language',
    ['en', 'zh'] as const,
    navigator.language.toLowerCase().startsWith('zh') ? 'zh' : 'en',
  )
  return (
    <Language.Provider value={language === 'zh'}>
      <App setLanguage={setLanguage} />
    </Language.Provider>
  )
}
createRoot(document.getElementById('root')!).render(<Root />)
