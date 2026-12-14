import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  bytes,
  filtered,
  nearest,
  parentPath,
  percent,
  ratio,
  reducePoints,
  segments,
  uptime,
} from '../src/format.ts'
import type { Entry } from '../src/api.ts'

test('blank limits, binary memory and decimal monthly traffic', () => {
  assert.equal(bytes(undefined), '—')
  assert.equal(bytes(0), '0 B')
  assert.equal(bytes(422_480_000_000), '422.48 GB')
  assert.equal(bytes(4 * 1024 ** 3, true), '4 GiB')
  assert.equal(bytes(1e12), '1 TB')
  assert.equal(percent(1.45), '145%')
  assert.equal(ratio(10, 0), 0)
  assert.equal(uptime(90000, true), '1 天 1 小时')
})
test('hidden files and case insensitive filtering, root navigation', () => {
  const entries = ['site.tar.gz', 'Example', '.Site'].map((name) => ({ name })) as Entry[]
  assert.equal(filtered(entries, ' sItE ', false).length, 1)
  assert.equal(filtered(entries, 'site', true).length, 2)
  assert.equal(parentPath('/home/demo/'), '/home')
  assert.equal(parentPath('/home'), '/')
  assert.equal(parentPath('/'), '/')
})
test('long ranges retain both series, boundaries and real gaps', () => {
  const data = Array.from({ length: 43200 }, (_, i) => ({ at: i, cpu: 0.2, memory: 0.5, up: 80, down: 100 }))
  data[888].cpu = 1
  data[891].memory = 0
  data[892].down = 9999
  data[897].up = 8888
  for (const mode of ['network', 'resources'] as const) {
    const thin = reducePoints(data, 600, mode)
    assert.ok(thin.length < 1000)
    assert.equal(thin[0], data[0])
    assert.equal(thin.at(-1), data.at(-1))
    for (const i of mode === 'network' ? [892, 897] : [888, 891]) assert.ok(thin.includes(data[i]))
    assert.ok(thin.every((p, i) => i === 0 || thin[i - 1].at < p.at))
  }
  assert.equal(nearest(data, 3.6), data[4])
  assert.equal(nearest(data, -500), data[0])
  assert.equal(nearest(data, 900000), data.at(-1))
  assert.equal(nearest([], 5), undefined)
  assert.equal(segments([data[0], data[2], data[100]], 3).length, 2)
})
