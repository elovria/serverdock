import { useEffect, useRef, useState } from 'react'
import { FitAddon } from '@xterm/addon-fit'
import { Terminal as XTerm } from '@xterm/xterm'
import '@xterm/xterm/css/xterm.css'
import { Eraser, Plug, Unplug } from 'lucide-react'
import { call, errorText } from './api'
import type { Server } from './api'
import { IconButton, Notice, Spinner, useLanguage } from './ui'

type Props = {
  session: string
  server: Server
  demo: boolean
  visible: boolean
  onConnection: (connected: boolean) => void
}
export default function Terminal({ session, server, demo, visible, onConnection }: Props) {
  const { t } = useLanguage()
  const screen = useRef<HTMLDivElement>(null)
  const terminal = useRef<XTerm | null>(null)
  const fit = useRef<FitAddon | null>(null)
  const current = useRef('')
  const alive = useRef(true)
  const [state, setState] = useState<'ready' | 'connecting' | 'connected' | 'closed'>('ready')
  const [issue, setIssue] = useState('')

  useEffect(() => {
    alive.current = true
    const term = new XTerm({
      cursorBlink: !demo,
      disableStdin: demo,
      allowProposedApi: false,
      scrollback: 4000,
      fontSize: 14,
      fontFamily: 'Consolas, "DejaVu Sans Mono", monospace',
      theme: {
        background: '#11232b',
        foreground: '#e4eeef',
        cursor: '#6ce3b0',
        selectionBackground: '#386478',
        green: '#77e4b5',
        blue: '#88beff',
      },
    })
    const fitAddon = new FitAddon()
    term.loadAddon(fitAddon)
    term.open(screen.current!)
    fit.current = fitAddon
    terminal.current = term
    let input = Promise.resolve()
    const data = term.onData((value) => {
      const id = current.current
      if (!id) return
      input = input
        .then(async () => {
          if (current.current === id) await call('WriteShell', session, id, value)
        })
        .catch((e) => {
          if (alive.current && current.current === id) setIssue(errorText(e))
        })
    })
    const size = term.onResize(({ cols, rows }) => {
      const id = current.current
      if (id)
        void call('ResizeShell', session, id, cols, rows).catch((e) => {
          if (current.current === id) setIssue(errorText(e))
        })
    })
    const observer = new ResizeObserver(() => {
      if (screen.current?.clientWidth) fitAddon.fit()
    })
    observer.observe(screen.current!)
    if (demo) {
      term.write('\x1b[32mdemo@server\x1b[0m:~$ uname -sr\r\nLinux 6.8.0\r\n')
      term.write(
        '\x1b[32mdemo@server\x1b[0m:~$ ls\r\n\x1b[34mbackups   logs   www\x1b[0m   compose.yaml   README.md   site.tar.gz\r\n',
      )
      term.write('\x1b[32mdemo@server\x1b[0m:~$ ')
    }
    return () => {
      alive.current = false
      const id = current.current
      current.current = ''
      if (id) void call('CloseShell', session, id).catch(() => {})
      observer.disconnect()
      data.dispose()
      size.dispose()
      term.dispose()
    }
  }, [session, demo])

  useEffect(() => {
    if (visible) {
      fit.current?.fit()
      if (current.current) terminal.current?.focus()
    }
  }, [visible])

  function disconnect() {
    const id = current.current
    current.current = ''
    if (id) void call('CloseShell', session, id).catch(() => {})
    if (alive.current) {
      setState('closed')
      onConnection(false)
    }
  }

  async function connect() {
    const term = terminal.current
    if (!term || demo || state === 'connecting' || current.current) return
    setIssue('')
    setState('connecting')
    onConnection(true)
    term.reset()
    fit.current?.fit()
    let id = ''
    try {
      id = await call('OpenShell', session, term.cols, term.rows)
      if (!alive.current) {
        await call('CloseShell', session, id)
        return
      }
      current.current = id
      setState('connected')
      term.focus()
      while (alive.current && current.current === id) {
        const output = await call('ReadShell', session, id)
        if (!alive.current || current.current !== id || output.closed) break
        if (output.data) {
          const bytes = Uint8Array.from(atob(output.data), (c) => c.charCodeAt(0))
          await new Promise<void>((done) => term.write(bytes, done))
        }
      }
    } catch (e) {
      if (alive.current && current.current === id) setIssue(errorText(e))
    } finally {
      if (alive.current && current.current === id) disconnect()
    }
  }

  return (
    <div className="page-stack terminal">
      <div className="page-title">
        <h1>{t('Terminal', '终端')}</h1>
        <span className="truncate">
          {server.username}@{server.host}
        </span>
        {!demo && (
          <>
            <IconButton label={t('Clear view', '清空视图')} onClick={() => terminal.current?.clear()}>
              <Eraser />
            </IconButton>
            {state === 'connected' ? (
              <button onClick={disconnect}>
                <Unplug />
                {t('Disconnect', '断开连接')}
              </button>
            ) : (
              <button className="primary" onClick={() => void connect()} disabled={state === 'connecting'}>
                {state === 'connecting' ? <Spinner /> : <Plug />}
                {state === 'closed' ? t('Reconnect', '重新连接') : t('Connect', '连接')}
              </button>
            )}
          </>
        )}
      </div>
      <Notice text={issue} />
      <div className="console">
        <div ref={screen} className="xterm-host" />
        {state === 'ready' && !demo && (
          <div className="terminal-start">
            <p>
              {t('Start an SSH session with', '即将连接')} {server.name}
            </p>
            <button onClick={() => void connect()}>{t('Connect via SSH', '连接 SSH')}</button>
          </div>
        )}
      </div>
      <p className="caption">
        {demo
          ? t(
              'Read-only example. No commands run in the offline demo.',
              '只读示例。离线演示不会执行任何命令。',
            )
          : state === 'closed'
            ? t('Session closed.', '会话已断开。')
            : t(
                'Changing servers closes this session. You can visit another page on this server without disconnecting.',
                '切换服务器将结束当前会话。在同一台服务器内切换页面会保留连接。',
              )}
      </p>
    </div>
  )
}
