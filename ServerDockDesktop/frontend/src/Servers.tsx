import { useState } from 'react'
import type { FormEvent } from 'react'
import { FileKey2, Fingerprint, Pencil, Plus, Server as Host, ShieldCheck, Trash2 } from 'lucide-react'
import { call, errorText } from './api'
import type { Identity, Overview, Secrets, Server } from './api'
import { supported } from './format'
import { CopyButton, Dialog, IconButton, Notice, Spinner, useLanguage } from './ui'

export function Servers({
  info,
  selected,
  select,
  edit,
  remove,
  add,
}: {
  info: Overview
  selected?: Server
  select: (s: Server) => void
  edit: (s: Server) => void
  remove: (s: Server) => void
  add: () => void
}) {
  const { t } = useLanguage()
  return (
    <div className="page-stack">
      <div className="page-title">
        <h1>{t('Servers', '服务器')}</h1>
        {!info.demo && (
          <button className="primary" onClick={add}>
            <Plus />
            {t('Add server', '添加服务器')}
          </button>
        )}
      </div>
      <section className="panel profiles">
        {info.servers.map((s) => (
          <div className="profile" key={s.id}>
            <button className="host-button" onClick={() => select(s)}>
              <Host />
              <span>
                <b className="truncate">{s.name}</b>
                <small className="truncate">
                  {s.username}@{s.host} · {s.port}
                </small>
              </span>
            </button>
            <div className="profile-details">
              <b>{s.provider}</b>
              <small>
                {info.demo
                  ? t('Demo', '演示')
                  : s.authentication === 'key'
                    ? t('Private key', '私钥')
                    : t('Password', '密码')}
                {s.sessionOnly && t(' · Session only', ' · 仅本次会话')}
              </small>
            </div>
            {selected?.id === s.id && (
              <span className="indicator good">
                <i />
                {t('Selected', '已选中')}
              </span>
            )}
            {!info.demo && (
              <div className="actions">
                <CopyButton label={t('Copy server ID', '复制服务器 ID')} value={s.id} />
                <IconButton label={t('Edit', '编辑') + ' · ' + s.name} onClick={() => edit(s)}>
                  <Pencil />
                </IconButton>
                <IconButton label={t('Remove', '移除') + ' · ' + s.name} onClick={() => remove(s)}>
                  <Trash2 />
                </IconButton>
              </div>
            )}
          </div>
        ))}
      </section>
      <p className="caption">
        {info.demo
          ? t('These profiles only exist in the offline demo.', '这些主机仅用于离线演示。')
          : t(
              'Select a server to open its dashboard. The CLI uses the same profiles and SSH fingerprints.',
              '选择一台服务器即可查看总览。CLI 与桌面版共用主机配置和 SSH 指纹。',
            )}
      </p>
    </div>
  )
}

const initial: Server = {
  id: '',
  revision: '',
  name: '',
  host: '',
  port: 22,
  username: '',
  authentication: 'password',
  fingerprint: '',
  provider: 'Generic Linux',
  hasCloudSecret: false,
  hasLoginSecret: false,
}
const providers = [
  'Generic Linux',
  ...supported,
  'DigitalOcean',
  'Alibaba Cloud',
  'Tencent Cloud',
  'Oracle Cloud',
]
type EditProps = { existing?: Server; close: () => void; saved: (s: Server, warning: string) => void }
export function Editor({ existing, close, saved }: EditProps) {
  const { t } = useLanguage()
  const [server, setServer] = useState(existing || initial)
  const [identity, setIdentity] = useState<Identity>()
  const [trusted, setTrusted] = useState(false)
  const [secrets, setSecrets] = useState<Secrets>({})
  const [clearLogin, setClearLogin] = useState(false)
  const [clearCloud, setClearCloud] = useState(false)
  const [issue, setIssue] = useState('')
  const [busy, setBusy] = useState('')
  const [cloud, setCloud] = useState(false)

  const sameEndpoint = existing?.host === server.host && existing.port === server.port
  const pinned =
    sameEndpoint && !!existing?.fingerprint && (!identity || existing.fingerprint === identity.fingerprint)
  const changed =
    sameEndpoint && !!existing?.fingerprint && identity && identity.fingerprint !== existing.fingerprint
  const fingerprint = identity?.fingerprint || (pinned ? existing.fingerprint : '')
  const reusableLogin =
    pinned &&
    existing.hasLoginSecret &&
    existing.username === server.username &&
    existing.authentication === server.authentication &&
    existing.keyFile === server.keyFile
  const reusableCloud =
    existing?.hasCloudSecret &&
    existing.provider === server.provider &&
    (existing.instance || '') === (server.instance || '') &&
    (existing.region || '') === (server.region || '')
  const key = server.authentication === 'key'
  const aws = server.provider === 'AWS Lightsail'
  const locked = !!busy
  const checked = pinned || !!(identity && trusted)
  const reuse = t('Leave blank to keep saved value', '留空保留原凭据')
  const update = (patch: Partial<Server>) => {
    setServer((old) => ({ ...old, ...patch }))
    setIssue('')
  }
  const updateAddress = (patch: Partial<Server>) => {
    setIdentity(undefined)
    setTrusted(false)
    setSecrets((old) => ({ ...old, password: '' }))
    update(patch)
  }
  function secret(field: keyof Secrets, value: string) {
    setSecrets((old) => ({ ...old, [field]: value }))
  }
  async function run(action: string, fn: () => Promise<void>) {
    if (locked) return
    setIssue('')
    setBusy(action)
    try {
      await fn()
    } catch (e) {
      setIssue(errorText(e))
    } finally {
      setBusy('')
    }
  }
  function probe() {
    setTrusted(false)
    setIdentity(undefined)
    void run('probe', async () => setIdentity(await call('Probe', server.host, server.port)))
  }
  function submit(e: FormEvent) {
    e.preventDefault()
    if (!server.name.trim() || !server.host.trim() || !server.username.trim() || (key && !server.keyFile)) {
      setIssue(t('Complete the SSH fields first.', '请先补全 SSH 连接信息。'))
      setCloud(false)
      return
    }
    if (!checked) {
      setCloud(false)
      setIssue(t('Verify the fingerprint before connecting.', '连接前请先核对指纹。'))
      return
    }
    if (!key && !secrets.password && !reusableLogin) {
      setCloud(false)
      setIssue(t('Enter the SSH password.', '请输入 SSH 密码。'))
      return
    }
    if (aws && !clearCloud && !secrets.token && (secrets.accessID || secrets.sessionToken)) {
      setCloud(true)
      setIssue(t('Enter all AWS credentials again to replace them.', '更新 AWS 凭据时请重新填写完整密钥。'))
      return
    }
    void run('save', async () => {
      const result = await call(
        'Save',
        { server: { ...server, fingerprint }, secrets, clearLogin, clearCloud },
        !!trusted,
      )
      saved(result.server, result.warning)
    })
  }

  return (
    <Dialog
      title={existing ? t('Edit server', '编辑服务器') : t('Add server', '添加服务器')}
      onClose={close}
      locked={locked}
      wide
    >
      <form onSubmit={submit} autoComplete="off" className="editor">
        <div className="tabs">
          <button type="button" aria-pressed={!cloud} onClick={() => setCloud(false)}>
            {t('SSH connection', 'SSH 连接')}
          </button>
          <button type="button" aria-pressed={cloud} onClick={() => setCloud(true)}>
            {t('Monthly transfer', '月度流量')}
          </button>
        </div>
        <fieldset disabled={locked} className="dialog-body">
          {!cloud ? (
            <>
              <div className="form-pair equal">
                <label>
                  {t('Display name', '显示名称')}
                  <input
                    autoFocus
                    required
                    maxLength={100}
                    value={server.name}
                    placeholder={t('Web server', '网站服务器')}
                    onChange={(e) => update({ name: e.target.value })}
                  />
                </label>
                <label>
                  {t('Provider', '服务商')}
                  <select
                    value={server.provider}
                    onChange={(e) => {
                      update({ provider: e.target.value, instance: '', region: '', quotaGB: 0 })
                      setClearCloud(false)
                      setSecrets({ password: secrets.password })
                    }}
                  >
                    {providers.map((p) => (
                      <option key={p} value={p}>
                        {p === 'Generic Linux' ? t(p, '通用 Linux') : p}
                      </option>
                    ))}
                  </select>
                </label>
              </div>
              <div className="form-pair">
                <label>
                  {t('Hostname or IP address', '主机名或 IP 地址')}
                  <input
                    required
                    spellCheck={false}
                    value={server.host}
                    placeholder="example.org"
                    onChange={(e) => updateAddress({ host: e.target.value.trim() })}
                  />
                </label>
                <label>
                  {t('Port', '端口')}
                  <input
                    required
                    type="number"
                    value={server.port || ''}
                    min="1"
                    max="65535"
                    onChange={(e) => updateAddress({ port: Number(e.target.value) })}
                  />
                </label>
              </div>
              <div className="form-pair equal">
                <label>
                  {t('Username', '用户名')}
                  <input
                    required
                    spellCheck={false}
                    value={server.username}
                    placeholder="ubuntu"
                    onChange={(e) => update({ username: e.target.value.trim() })}
                  />
                </label>
                <label>
                  {t('Authentication', '登录方式')}
                  <select
                    value={server.authentication}
                    onChange={(e) => {
                      update({ authentication: e.target.value as Server['authentication'], keyFile: '' })
                      secret('password', '')
                      setClearLogin(false)
                    }}
                  >
                    <option value="password">{t('Password', '密码')}</option>
                    <option value="key">{t('Private key', '私钥')}</option>
                  </select>
                </label>
              </div>
              {key && (
                <div className="key-picker">
                  <label>
                    {t('Private key file', '私钥文件')}
                    <input
                      readOnly
                      value={server.keyFile || ''}
                      placeholder={t('Select a local file', '选择本机文件')}
                    />
                  </label>
                  <button
                    type="button"
                    onClick={() =>
                      void run('file', async () => {
                        const keyFile = await call('ChooseKey')
                        if (keyFile) {
                          update({ keyFile })
                          secret('password', '')
                        }
                      })
                    }
                  >
                    <FileKey2 />
                    {t('Choose', '选择')}
                  </button>
                </div>
              )}
              <label>
                {key ? t('Passphrase (optional)', '私钥口令（可选）') : t('SSH password', 'SSH 密码')}
                <input
                  type="password"
                  autoComplete="new-password"
                  disabled={clearLogin}
                  value={secrets.password || ''}
                  placeholder={reusableLogin && !clearLogin ? reuse : ''}
                  onChange={(e) => secret('password', e.target.value)}
                />
              </label>
              {key && reusableLogin && (
                <label className="check">
                  <input
                    type="checkbox"
                    checked={clearLogin}
                    onChange={(e) => setClearLogin(e.target.checked)}
                  />
                  {t('Remove saved passphrase', '清除已保存的私钥口令')}
                </label>
              )}
              <div className="trust">
                <div className="barline">
                  {pinned || checked ? <ShieldCheck className="good" /> : <Fingerprint />}
                  <b>{t('Host fingerprint', '主机指纹')}</b>
                  <button
                    type="button"
                    className="compact"
                    disabled={!server.host || !server.port}
                    onClick={probe}
                  >
                    {busy === 'probe' ? <Spinner /> : null}
                    {pinned || identity ? t('Check again', '重新获取') : t('Get fingerprint', '获取指纹')}
                  </button>
                </div>
                {changed && (
                  <Notice
                    text={t(
                      'The host key has changed. Verify the replacement with your provider.',
                      '主机指纹已更改。请先向服务商核实新指纹。',
                    )}
                  />
                )}
                {fingerprint && (
                  <div className="key-line">
                    <code>{fingerprint}</code>
                    <CopyButton value={fingerprint} label={t('Copy fingerprint', '复制主机指纹')} />
                  </div>
                )}
                {pinned ? (
                  <p className="caption">
                    {t(
                      'Saved fingerprint. Checked on every connection.',
                      '已保存指纹，每次连接都会重新核对。',
                    )}
                  </p>
                ) : identity ? (
                  <label className="check">
                    <input type="checkbox" checked={trusted} onChange={(e) => setTrusted(e.target.checked)} />
                    {t('I verified this fingerprint independently.', '我已通过可信渠道核对该指纹。')} (
                    {identity.algorithm})
                  </label>
                ) : (
                  <p className="caption">
                    {t(
                      'Fetching the host key sends no login credentials. Compare it with your provider’s console.',
                      '获取指纹时不会发送登录凭据。请与服务商控制台中的指纹核对。',
                    )}
                  </p>
                )}
              </div>
            </>
          ) : (
            <>
              <h3>{server.provider}</h3>
              {supported.includes(server.provider) ? (
                <>
                  <p className="caption">
                    {t(
                      'Optional. Use read-only access. Leave these fields empty for SSH monitoring only.',
                      '可选。建议使用只读权限。仅使用 SSH 监控时，这些字段可留空。',
                    )}
                  </p>
                  <label>
                    {aws
                      ? t('Instance name', '实例名称')
                      : server.provider === 'BandwagonHost'
                        ? 'VEID'
                        : t('Instance ID', '实例 ID')}
                    <input
                      spellCheck={false}
                      value={server.instance || ''}
                      onChange={(e) => update({ instance: e.target.value.trim() })}
                    />
                  </label>
                  {aws && (
                    <>
                      <label>
                        {t('Region', '区域')}
                        <input
                          value={server.region || ''}
                          placeholder="us-east-1"
                          onChange={(e) => update({ region: e.target.value.trim() })}
                        />
                      </label>
                      <label>
                        Access Key ID
                        <input
                          autoComplete="off"
                          disabled={clearCloud}
                          value={secrets.accessID || ''}
                          placeholder={reusableCloud ? reuse : ''}
                          onChange={(e) => secret('accessID', e.target.value)}
                        />
                      </label>
                    </>
                  )}
                  <label>
                    {aws
                      ? 'Secret Access Key'
                      : server.provider === 'BandwagonHost'
                        ? 'KiwiVM API key'
                        : 'API token'}
                    <input
                      type="password"
                      autoComplete="new-password"
                      disabled={clearCloud}
                      value={secrets.token || ''}
                      placeholder={reusableCloud && !clearCloud ? reuse : ''}
                      onChange={(e) => secret('token', e.target.value)}
                    />
                  </label>
                  {aws && (
                    <label>
                      {t('Session token (optional)', '会话令牌（可选）')}
                      <input
                        autoComplete="new-password"
                        type="password"
                        disabled={clearCloud}
                        value={secrets.sessionToken || ''}
                        onChange={(e) => secret('sessionToken', e.target.value)}
                      />
                    </label>
                  )}
                  <label>
                    {t('Custom transfer limit in GB (optional)', '自定义流量配额（GB，可选）')}
                    <input
                      type="number"
                      min="0"
                      max="1000000000"
                      step="any"
                      value={server.quotaGB || ''}
                      placeholder={t('Use provider plan', '使用服务商配额')}
                      onChange={(e) => update({ quotaGB: Number(e.target.value) })}
                    />
                  </label>
                  {reusableCloud && (
                    <label className="check">
                      <input
                        type="checkbox"
                        checked={clearCloud}
                        onChange={(e) => setClearCloud(e.target.checked)}
                      />
                      {t('Remove saved API credentials', '清除已保存的 API 凭据')}
                    </label>
                  )}
                </>
              ) : (
                <p>
                  {t(
                    'Select AWS Lightsail, Vultr, Hetzner Cloud or BandwagonHost in SSH connection to set up monthly usage.',
                    '在 SSH 连接中选择 AWS Lightsail、Vultr、Hetzner Cloud 或搬瓦工后即可设置月流量。',
                  )}
                </p>
              )}
            </>
          )}
          <label className="check">
            <input
              type="checkbox"
              checked={!!server.sessionOnly}
              onChange={(e) => update({ sessionOnly: e.target.checked })}
            />
            {t('Keep credentials in this session only', '仅在本次会话保留凭据')}
          </label>
          <p className="caption storage-note">
            {server.sessionOnly
              ? t(
                  'Saved profiles remain. Other CLI processes cannot reuse these secrets.',
                  '保留主机配置。单独运行的 CLI 无法使用本次会话的凭据。',
                )
              : t(
                  'Passwords and API credentials go to your system keyring. Private keys stay in their original files.',
                  '密码和 API 凭据存入系统凭据库。私钥保留在原文件中。',
                )}
          </p>
        </fieldset>
        <Notice text={issue} />
        <div className="dialog-actions">
          <button type="button" disabled={locked} onClick={close}>
            {t('Cancel', '取消')}
          </button>
          <button className="primary" type="submit" disabled={locked}>
            {busy === 'save' && <Spinner />}
            {t('Test SSH & save', '测试 SSH 并保存')}
          </button>
        </div>
      </form>
    </Dialog>
  )
}
