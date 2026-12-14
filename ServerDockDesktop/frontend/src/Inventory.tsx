import { useEffect, useRef, useState } from 'react'
import { RefreshCw, Search } from 'lucide-react'
import { call } from './api'
import { match } from './format'
import { IconButton, Notice, Spinner, useLanguage, useRequest, Wait } from './ui'

export function Inventory({ session, kind }: { session: string; kind: 'processes' | 'services' }) {
  const { t } = useLanguage()
  const { data, loading, error, run } = useRequest(() => call('Inventory', session, kind))
  const [query, setQuery] = useState('')
  const [sort, setSort] = useState<'cpu' | 'memory' | 'pid'>('cpu')
  const search = useRef<HTMLInputElement>(null)
  useEffect(() => {
    function key(e: KeyboardEvent) {
      if (!e.ctrlKey || document.querySelector('dialog[open]')) return
      if (e.key.toLowerCase() === 'r') {
        e.preventDefault()
        void run()
      }
      if (e.key.toLowerCase() === 'f') {
        e.preventDefault()
        search.current?.select()
      }
    }
    document.addEventListener('keydown', key)
    return () => document.removeEventListener('keydown', key)
  }, [run])
  const services = kind === 'services'
  const items =
    data?.services.filter((s) => match([s.unit, s.description, s.state, s.active].join(' '), query)) || []
  const rows =
    data?.processes
      .filter((p) => match([p.name, p.user, p.pid].join(' '), query))
      .sort((a, b) => (sort === 'pid' ? a.pid - b.pid : b[sort] - a[sort])) || []
  const count = services ? items.length : rows.length
  return (
    <div className="page-stack">
      <div className="page-title">
        <h1>{services ? t('Services', '服务') : t('Processes', '进程')}</h1>
        <div className="search">
          <Search />
          <input
            type="search"
            ref={search}
            placeholder={t('Filter list', '筛选列表') + '   Ctrl+F'}
            aria-label={t('Filter list', '筛选列表')}
            value={query}
            onChange={(e) => setQuery(e.target.value)}
          />
        </div>
        {!services && (
          <select
            aria-label={t('Sort by', '排序')}
            value={sort}
            onChange={(e) => setSort(e.target.value as typeof sort)}
          >
            <option value="cpu">CPU ↓</option>
            <option value="memory">{t('Memory', '内存')} ↓</option>
            <option value="pid">PID ↑</option>
          </select>
        )}
        <IconButton label={t('Refresh', '刷新') + ' (Ctrl+R)'} onClick={run} disabled={loading}>
          {loading ? <Spinner /> : <RefreshCw />}
        </IconButton>
      </div>
      <Notice text={error} retry={run} />
      {loading && !data ? (
        <Wait />
      ) : (
        data && (
          <section className="panel listing">
            <div className="table-wrap">
              {services ? (
                <table>
                  <thead>
                    <tr>
                      <th>{t('Unit', '单元')}</th>
                      <th className="state">{t('State', '状态')}</th>
                      <th>{t('Description', '描述')}</th>
                    </tr>
                  </thead>
                  <tbody>
                    {items.map((s) => (
                      <tr key={s.unit}>
                        <td className="truncate" title={s.unit}>
                          {s.unit}
                        </td>
                        <td>
                          <span
                            className={
                              'indicator ' +
                              (s.active === 'active' ? 'good' : s.active === 'failed' ? 'bad' : '')
                            }
                          >
                            <i />
                            {s.state}
                          </span>
                        </td>
                        <td className="truncate" title={s.description}>
                          {s.description || '—'}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              ) : (
                <table>
                  <thead>
                    <tr>
                      <th className="number">PID</th>
                      <th>{t('Process', '进程名')}</th>
                      <th>{t('User', '用户')}</th>
                      <th className="number">CPU</th>
                      <th className="number">{t('Memory', '内存')}</th>
                    </tr>
                  </thead>
                  <tbody>
                    {rows.map((p) => (
                      <tr key={p.pid}>
                        <td>{p.pid}</td>
                        <td className="truncate" title={p.name}>
                          {p.name}
                        </td>
                        <td className="truncate" title={p.user}>
                          {p.user}
                        </td>
                        <td>{p.cpu.toFixed(1)}%</td>
                        <td>{p.memory.toFixed(1)}%</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              )}
              {!count && <p className="wait">{t('No results', '没有匹配结果')}</p>}
            </div>
            <div className="listing-foot">
              <span>
                {count} {t('items', '项')}
                {data.limited && t(' · Partial list', ' · 仅显示部分结果')}
              </span>
              <span>
                {services ? 'systemd' : 'ps'} · {t('Read only', '只读')}
              </span>
            </div>
          </section>
        )
      )}
    </div>
  )
}
