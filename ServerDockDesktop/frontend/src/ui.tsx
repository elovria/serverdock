import { createContext, useCallback, useContext, useEffect, useRef, useState } from 'react'
import type { ButtonHTMLAttributes, ReactNode } from 'react'
import { AlertCircle, Check, Copy, LoaderCircle, RefreshCw, X } from 'lucide-react'
import { call, errorText } from './api'

export const Language = createContext(false)
export function useLanguage() {
  const zh = useContext(Language)
  return { zh, t: (en: string, cn: string) => (zh ? cn : en) }
}
export function usePreference<T extends string>(key: string, choices: readonly T[], fallback: T) {
  const [value, setValue] = useState<T>(() => {
    try {
      const saved = localStorage.getItem('serverdock.' + key) as T
      if (choices.includes(saved)) return saved
    } catch {
      /* Keep the preferences in memory in restricted WebViews. */
    }
    return fallback
  })
  useEffect(() => {
    try {
      localStorage.setItem('serverdock.' + key, value)
    } catch {
      /* in-memory */
    }
  }, [key, value])
  return [value, setValue] as const
}

export function IconButton({
  label,
  children,
  className = '',
  ...props
}: ButtonHTMLAttributes<HTMLButtonElement> & { label: string }) {
  return (
    <button type="button" aria-label={label} title={label} className={'icon-button ' + className} {...props}>
      {children}
    </button>
  )
}
export function CopyButton({ value, label }: { value: string; label: string }) {
  const [copied, setCopied] = useState(false)
  const [message, setMessage] = useState('')
  const { t } = useLanguage()
  useEffect(() => {
    if (copied) {
      const timer = setTimeout(() => setCopied(false), 1900)
      return () => clearTimeout(timer)
    }
  }, [copied])
  return (
    <IconButton
      label={message || (copied ? t('Copied', '已复制') : label)}
      onClick={() => {
        setMessage('')
        call('Copy', value)
          .then(() => setCopied(true))
          .catch((e) => setMessage(errorText(e)))
      }}
    >
      {message ? <AlertCircle className="bad" /> : copied ? <Check className="good" /> : <Copy />}
    </IconButton>
  )
}
export function Spinner() {
  return <LoaderCircle className="spin" aria-hidden="true" />
}
export function Wait({ children }: { children?: ReactNode }) {
  const { t } = useLanguage()
  return (
    <div className="wait" role="status">
      <Spinner />
      {children || t('Loading…', '正在载入…')}
    </div>
  )
}
const errors: Record<string, string> = {
  'context canceled': '操作已取消。',
  'context deadline exceeded': '连接超时，请检查网络和服务器状态。',
  'SSH host key changed. Connection blocked. Verify the new fingerprint independently.':
    '主机指纹已更改，已阻止连接。请通过可信渠道核实新指纹。',
  'The selected server changed. Reload it before continuing.': '服务器配置发生了变化，请重新选择主机。',
  'Cannot read the system keyring. Unlock it or replace the saved credential.':
    '无法读取系统凭据库。请解锁凭据库或重新填写凭据。',
  'System keyring unavailable. Unlock it or choose session-only credentials.':
    '系统凭据库不可用。请解锁凭据库，或选择仅在本次会话中保存凭据。',
  'This profile uses a session-only secret. Re-enter it in the app or save it in your system keyring.':
    '这台主机的凭据仅限上次会话。请编辑主机，重新输入凭据。',
  'Destination already exists. Choose a different name.': '目标文件已存在，请换个文件名。',
  'Enter the SSH password for this account': '请输入此账号的 SSH 密码。',
  'Verify and trust this SSH host key first': '请先核对并信任 SSH 主机指纹。',
  'Complete the cloud instance and API settings, or leave them empty for SSH only':
    '请补全实例信息和 API 凭据。只用 SSH 时可留空。',
  'Cannot list services. The server must be running systemd.': '无法读取服务列表。服务器需要运行 systemd。',
  'No metered transfer data for this month': '服务商本月尚无流量数据。',
  'Enter an SSH hostname or IP address and a port from 1 to 65535':
    '请输入主机名或 IP 地址，以及 1 到 65535 之间的端口。',
}
export function Notice({
  text,
  retry,
  children,
}: {
  text: string
  retry?: () => void
  children?: ReactNode
}) {
  const { zh, t } = useLanguage()
  if (!text) return null
  const message =
    zh && text.includes('SSH host key changed.')
      ? errors['SSH host key changed. Connection blocked. Verify the new fingerprint independently.']
      : zh
        ? errors[text] || text
        : text
  return (
    <div className="notice" role="alert">
      <AlertCircle />
      <span>{message}</span>
      {retry && (
        <button className="compact" onClick={retry}>
          <RefreshCw />
          {t('Retry', '重试')}
        </button>
      )}
      {children}
    </div>
  )
}

export function Dialog({
  title,
  children,
  onClose,
  locked = false,
  wide = false,
}: {
  title: string
  children: ReactNode
  onClose: () => void
  locked?: boolean
  wide?: boolean
}) {
  const ref = useRef<HTMLDialogElement>(null)
  const { t } = useLanguage()
  useEffect(() => {
    const el = ref.current!
    el.showModal()
    el.querySelector<HTMLInputElement>('input[required]')?.focus()
    return () => el.close()
  }, [])
  return (
    <dialog
      ref={ref}
      className={wide ? 'wide' : ''}
      aria-label={title}
      onCancel={(e) => {
        e.preventDefault()
        if (!locked) onClose()
      }}
    >
      <div className="dialog-title">
        <h2>{title}</h2>
        <IconButton label={t('Close', '关闭')} disabled={locked} onClick={onClose}>
          <X />
        </IconButton>
      </div>
      {children}
    </dialog>
  )
}

export type RequestState<T> = { data?: T; loading: boolean; error: string }
export function useRequest<T>(fn: () => Promise<T>, enabled = true) {
  const [state, setState] = useState<RequestState<T>>({ loading: enabled, error: '' })
  const active = useRef(false)
  const pending = useRef(false)
  const latest = useRef(fn)
  latest.current = fn
  const run = useCallback(async () => {
    if (pending.current) return
    pending.current = true
    setState((old) => ({ ...old, loading: true, error: '' }))
    try {
      const data = await latest.current()
      if (active.current) setState({ data, loading: false, error: '' })
    } catch (e) {
      if (active.current) setState((old) => ({ ...old, loading: false, error: errorText(e) }))
    } finally {
      pending.current = false
    }
  }, [])
  useEffect(() => {
    active.current = true
    if (enabled) void run()
    return () => {
      active.current = false
    }
  }, [enabled, run])
  return { ...state, run }
}
