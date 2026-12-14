import { useEffect, useState } from 'react'
import {
  ArrowDownCircle,
  ArrowLeftRight,
  ArrowUpCircle,
  ChevronRight,
  CircleCheck,
  Clock3,
  Cpu,
  FolderOpen,
  HardDrive,
  MemoryStick,
  Pencil,
  RefreshCw,
  Server as Host,
  SquareTerminal,
} from 'lucide-react'
import { call } from './api'
import type { Metrics, Point, Server, Traffic } from './api'
import { bytes, clamp, clock, day, percent, point, ratio, supported, uptime } from './format'
import { CopyButton, IconButton, Notice, Spinner, useLanguage, useRequest, Wait } from './ui'
import type { RequestState } from './ui'
import { Trend } from './Trend'

export type MonitorPage = 'overview' | 'network' | 'traffic'
type Props = {
  session: string
  server: Server
  demo: boolean
  active: boolean
  page: MonitorPage
  interval: string
  setInterval: (v: string) => void
  edit: () => void
  navigate: (page: 'files' | 'terminal' | 'traffic' | 'network') => void
}

function Meter({ value, tone }: { value: number; tone: string }) {
  return (
    <div
      className={'meter ' + tone}
      role="meter"
      aria-label={percent(value)}
      aria-valuemin={0}
      aria-valuemax={100}
      aria-valuenow={Math.round(clamp(value) * 100)}
    >
      <div style={{ transform: 'scaleX(' + clamp(value) + ')' }} />
    </div>
  )
}
function Resources({ m }: { m: Metrics }) {
  const { t } = useLanguage()
  const usage = (used: number, total: number) => bytes(used, true, 1) + ' / ' + bytes(total, true, 1)
  const metrics = [
    {
      label: 'CPU',
      icon: Cpu,
      color: 'blue',
      value: m.cpuUsage,
      note: m.cpuCores + ' ' + t('logical cores', '个逻辑核心'),
    },
    {
      label: t('Memory', '内存'),
      icon: MemoryStick,
      color: 'purple',
      value: ratio(m.memoryUsed, m.memoryTotal),
      note: usage(m.memoryUsed, m.memoryTotal),
    },
    {
      label: t('Disk', '磁盘'),
      icon: HardDrive,
      color: 'orange',
      value: ratio(m.diskUsed, m.diskTotal),
      note: usage(m.diskUsed, m.diskTotal),
    },
    {
      label: t('Swap', '交换空间'),
      icon: ArrowLeftRight,
      color: 'teal',
      value: ratio(m.swapUsed, m.swapTotal),
      note: m.swapTotal ? usage(m.swapUsed, m.swapTotal) : t('Disabled', '未启用'),
    },
  ]
  return (
    <section className="panel resources" aria-label={t('Resource usage', '资源占用')}>
      {metrics.map(({ label, icon: Icon, color, value, note }) => (
        <div className="resource" key={color}>
          <div className="barline">
            <Icon className={color} />
            <h3>{label}</h3>
            <strong>{color === 'teal' && !m.swapTotal ? '—' : percent(value)}</strong>
          </div>
          <Meter value={value} tone={color} />
          <small>{note}</small>
        </div>
      ))}
    </section>
  )
}
function Network({ m, details, open }: { m: Metrics; details: boolean; open: () => void }) {
  const { t } = useLanguage()
  return (
    <section className="panel network">
      <div className="barline">
        {details ? (
          <h2>{t('Interface', '网络接口')}</h2>
        ) : (
          <button className="section-link" onClick={open}>
            {t('Network', '网络')}
            <ChevronRight />
          </button>
        )}
        <small>{m.networkInterface}</small>
      </div>
      <div className="rate">
        <ArrowDownCircle className="blue" />
        {t('Download', '下载')}
        <b>{bytes(m.networkDownloadRate, false, 1)}/s</b>
      </div>
      <div className="rate">
        <ArrowUpCircle className="teal" />
        {t('Upload', '上传')}
        <b>{bytes(m.networkUploadRate, false, 1)}/s</b>
      </div>
      <div className="rule" />
      {details ? (
        <>
          <h3>{t('Interface totals', '网卡累计流量')}</h3>
          <div className="rate">
            {t('Received', '接收')}
            <b>{bytes(m.networkReceivedTotal)}</b>
          </div>
          <div className="rate">
            {t('Sent', '发送')}
            <b>{bytes(m.networkSentTotal)}</b>
          </div>
        </>
      ) : (
        <>
          <h3>{t('Load average', '平均负载')}</h3>
          <div className="load">
            {[m.load1, m.load5, m.load15].map((load, i) => (
              <span key={i}>
                <b>{load.toFixed(2)}</b>
                <small>
                  {[1, 5, 15][i]} {t('min', '分钟')}
                </small>
              </span>
            ))}
          </div>
        </>
      )}
    </section>
  )
}

function Usage({
  state,
  server,
  detailed,
  open,
  edit,
  refresh,
}: {
  state: RequestState<Traffic>
  server: Server
  detailed: boolean
  open: () => void
  edit: () => void
  refresh: () => void
}) {
  const { zh, t } = useLanguage()
  const { data: v, error, loading } = state
  const enabled = server.hasCloudSecret && supported.includes(server.provider)
  const color = (v?.usagePercentage || 0) >= 1 ? 'red' : (v?.usagePercentage || 0) >= 0.8 ? 'orange' : 'green'
  const quota = v?.quotaSource
  return (
    <section className="panel usage">
      <div className="barline">
        {detailed ? (
          <h2>{t('Monthly transfer', '月度流量')}</h2>
        ) : (
          <button className="section-link" onClick={open}>
            {t('Monthly transfer', '月度流量')}
            <ChevronRight />
          </button>
        )}
        {v && (
          <small>
            {t('Resets', '下次重置')} {day(v.nextReset, zh)}
          </small>
        )}
        {enabled && (
          <IconButton label={t('Refresh transfer', '刷新月度流量')} disabled={loading} onClick={refresh}>
            {loading ? <Spinner /> : <RefreshCw />}
          </IconButton>
        )}
      </div>
      {!enabled ? (
        <div className="setup">
          <p>
            {supported.includes(server.provider)
              ? t(
                  'Add a read-only API credential to see this month’s usage.',
                  '添加只读 API 凭据后即可查看本月用量。',
                )
              : t(
                  'Monthly usage is available for Lightsail, Vultr, Hetzner Cloud and BandwagonHost.',
                  '支持 Lightsail、Vultr、Hetzner Cloud 和搬瓦工的月度流量。',
                )}
          </p>
          <button onClick={edit}>{t('Edit server', '编辑服务器')}</button>
        </div>
      ) : (
        <>
          <Notice text={error} retry={refresh} />
          {!v && loading && <Wait>{t('Reading usage…', '正在查询月流量…')}</Wait>}
          {v && (
            <>
              <div className="amount">
                <strong>{bytes(v.used)}</strong>
                {v.limit ? (
                  <span>
                    {t('of', '共')} {bytes(v.limit)}
                  </span>
                ) : (
                  <span>{t('No quota available', '暂无配额信息')}</span>
                )}
                <b>{v.usagePercentage != null && percent(v.usagePercentage)}</b>
              </div>
              {v.usagePercentage != null && <Meter value={v.usagePercentage} tone={color} />}
              <div className="barline footnote">
                <span>
                  {v.remaining != null
                    ? t(bytes(v.remaining) + ' remaining', '剩余 ' + bytes(v.remaining))
                    : server.provider}
                </span>
                <span>
                  {(v.usagePercentage || 0) > 1
                    ? t('Quota exceeded', '已超出配额')
                    : t('Updated', '更新于') + ' ' + clock(v.lastUpdated, true)}
                </span>
              </div>
              {detailed && (
                <dl className="facts">
                  <div>
                    <dt>{t('Provider', '服务商')}</dt>
                    <dd>{server.provider}</dd>
                  </div>
                  <div>
                    <dt>{t('Counted traffic', '统计口径')}</dt>
                    <dd>
                      {server.provider === 'AWS Lightsail'
                        ? t('Inbound + outbound', '入站与出站之和')
                        : server.provider === 'BandwagonHost'
                          ? t('Provider counter', '服务商计数')
                          : t('Outbound', '出站')}
                    </dd>
                  </div>
                  <div>
                    <dt>{t('Inbound', '入站')}</dt>
                    <dd>{bytes(v.inbound)}</dd>
                  </div>
                  <div>
                    <dt>{t('Outbound', '出站')}</dt>
                    <dd>{bytes(v.outbound)}</dd>
                  </div>
                  <div>
                    <dt>{t('Quota source', '配额来源')}</dt>
                    <dd>
                      {quota === 'demo'
                        ? t('Demo', '演示数据')
                        : quota === 'override'
                          ? t('Manual', '自定义')
                          : quota === 'unknown'
                            ? '—'
                            : t('Provider plan', '服务商套餐')}
                    </dd>
                  </div>
                  <div>
                    <dt>{t('Next reset', '下次重置')}</dt>
                    <dd>{new Date(v.nextReset).toLocaleString(zh ? 'zh-CN' : 'en-GB')}</dd>
                  </div>
                </dl>
              )}
            </>
          )}
        </>
      )}
    </section>
  )
}

export function Dashboard({
  session,
  server,
  page,
  demo,
  active,
  interval,
  setInterval,
  edit,
  navigate,
}: Props) {
  const { t, zh } = useLanguage()
  const [live, setLive] = useState<Point[]>([])
  const remote = useRequest(() => call('Status', session))
  const usage = useRequest(
    () => call('Traffic', session),
    server.hasCloudSecret && supported.includes(server.provider),
  )
  const { data: latest, loading, error, run } = remote
  const m = latest?.metrics
  const traffic = page === 'traffic'
  const refresh = traffic ? usage.run : run
  const canRefresh = !traffic || server.hasCloudSecret
  const busy = traffic ? usage.loading : loading
  useEffect(() => {
    if (!m) return
    const next = point(m)
    setLive((existing) => {
      if ((existing.at(-1)?.at || 0) >= next.at) return existing
      const prev = existing.at(-2)
      const tail = existing.at(-1)
      // Retain one point per minute plus the newest reading while the view is open.
      const replace = prev && tail && Math.floor(prev.at / 60000) === Math.floor(tail.at / 60000)
      return existing.slice(-43200, replace ? -1 : undefined).concat(next)
    })
  }, [m])
  useEffect(() => {
    if (!active || traffic || interval === '0' || error || loading) return
    const timer = window.setTimeout(() => void run(), Number(interval) * 1000)
    return () => window.clearTimeout(timer)
  }, [active, traffic, interval, error, loading, run])
  useEffect(() => {
    if (!active) return
    const onKey = (e: KeyboardEvent) => {
      if (e.ctrlKey && e.key.toLowerCase() === 'r' && !document.querySelector('dialog[open]')) {
        e.preventDefault()
        if (canRefresh) void refresh()
      }
    }
    document.addEventListener('keydown', onKey)
    return () => document.removeEventListener('keydown', onKey)
  }, [active, canRefresh, refresh])
  return (
    <>
      <div className="host-row">
        <div className="host-icon">
          <Host />
        </div>
        <div className="host-meta">
          <div className="host-title">
            <h1 title={server.name}>{server.name}</h1>
            {demo ? (
              <span className="demo-label">{t('Offline demo', '离线演示')}</span>
            ) : (
              !traffic && (
                <span className={'indicator ' + (error ? 'bad' : m ? 'good' : '')}>
                  <i />
                  {error ? t('Paused', '已暂停') : m ? t('Connected', '已连接') : t('Connecting', '连接中')}
                </span>
              )
            )}
          </div>
          <div className="metadata">
            <span title={server.host}>{server.host}</span>
            {m && <span>{m.operatingSystem}</span>}
            <span>{server.provider}</span>
          </div>
        </div>
        {m && !traffic && (
          <div className="uptime">
            <div>
              <Clock3 />
              {uptime(m.uptime, zh)}
            </div>
            <small>
              {t('Sampled', '采样于')} {clock(m.timestamp)}
            </small>
          </div>
        )}
        <div className="actions host-actions">
          <IconButton label={t('Open files', '打开文件')} onClick={() => navigate('files')}>
            <FolderOpen />
          </IconButton>
          <IconButton label={t('Open terminal', '打开终端')} onClick={() => navigate('terminal')}>
            <SquareTerminal />
          </IconButton>
          {!demo && (
            <IconButton label={t('Edit server', '编辑服务器')} onClick={edit}>
              <Pencil />
            </IconButton>
          )}
        </div>
      </div>
      {!traffic && (
        <>
          <Notice text={error} retry={run}>
            {!demo && <button onClick={edit}>{t('Edit', '编辑')}</button>}
          </Notice>
          <Notice text={latest?.warning || ''} />
          {m ? (
            <div className={error ? 'stale' : ''}>
              {error && (
                <p className="caption">
                  {t(
                    'Showing the last successful reading. Automatic polling is paused.',
                    '正在显示最后一次成功采样，自动刷新已暂停。',
                  )}
                </p>
              )}
              {page === 'overview' && <Resources m={m} />}
              <div className="trend-layout">
                <Trend
                  session={session}
                  mode={page === 'network' ? 'network' : 'resources'}
                  live={live}
                  demo={demo}
                />
                <Network m={m} details={page === 'network'} open={() => navigate('network')} />
              </div>
              {page === 'network' && (
                <p className="caption">
                  {t(
                    'Network counters reset when the server restarts or its interface changes. Monthly usage comes from your provider.',
                    '网卡累计值可能在重启或更换接口时归零。月度用量由服务商单独统计。',
                  )}
                </p>
              )}
            </div>
          ) : loading ? (
            <section className="panel">
              <Wait>{t('Measuring CPU and network rates…', '正在采集 CPU 和网速…')}</Wait>
            </section>
          ) : null}
        </>
      )}
      <Usage
        state={usage}
        server={server}
        detailed={traffic}
        open={() => navigate('traffic')}
        edit={edit}
        refresh={usage.run}
      />
      <div className="monitor-tools">
        {demo ? (
          <span className="hint">
            <CircleCheck />
            {t('Sample data only · No network connections', '仅使用样例数据，未连接网络')}
          </span>
        ) : (
          <div className="agent-command">
            <code>{'serverdock ' + (traffic ? 'traffic' : 'status') + ' ' + server.id}</code>
            <CopyButton
              value={'serverdock ' + (traffic ? 'traffic' : 'status') + ' ' + server.id}
              label={t('Copy CLI command', '复制 CLI 命令')}
            />
          </div>
        )}
        {!traffic && (
          <label className="inline">
            {t('Refresh', '刷新')}
            <select
              aria-label={t('Refresh interval', '刷新间隔')}
              value={interval}
              onChange={(e) => setInterval(e.target.value)}
            >
              <option value="0">{t('Manual', '手动')}</option>
              {[5, 15, 30, 60].map((n) => (
                <option key={n} value={n}>
                  {n} {t('sec', '秒')}
                </option>
              ))}
            </select>
          </label>
        )}
        {canRefresh && (
          <IconButton
            label={t('Refresh now', '立即刷新') + ' (Ctrl+R)'}
            disabled={busy}
            onClick={() => void refresh()}
          >
            {busy ? <Spinner /> : <RefreshCw />}
          </IconButton>
        )}
      </div>
    </>
  )
}
