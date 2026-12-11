import { describe, expect, it } from 'vitest'
import { parseRoute, primaryFor, routeHash, TAB_KEYS, PHONE_SCREENS } from '../router'

describe('hash routes', () => {
  it('reads every tab from its hash', () => {
    for (const tab of [...TAB_KEYS, ...PHONE_SCREENS]) {
      expect(parseRoute(routeHash({ kind: 'tab', tab }))).toEqual({ kind: '进入', tab })
    }
  })

  it('lights Agents for Home and Sessions and maps the other shell routes', () => {
    expect(primaryFor('home')).toBe('智能体')
    expect(primaryFor('agents')).toBe('智能体')
    expect(primaryFor('inbox')).toBe('收件箱')
    expect(primaryFor('new')).toBe('新建')
    expect(primaryFor('more')).toBe('更多')
    expect(primaryFor('flows')).toBe('更多')
  })

  it('reads an agent route', () => {
    expect(parseRoute('#/agent/alpha001')).toEqual({ kind: '智能体', id: 'alpha001' })
    expect(routeHash({ kind: 'agent', id: 'alpha001' })).toBe('#/agent/alpha001')
  })

  it('writes a #/ path', () => {
    expect(routeHash({ kind: 'tab', tab: 'flows' })).toBe('#/flows')
  })

  it('tolerates a trailing slash, a missing slash and a query', () => {
    expect(parseRoute('#/flows/')).toEqual({ kind: '进入', tab: '定时任务' })
    expect(parseRoute('#flows')).toEqual({ kind: '进入', tab: '定时任务' })
    expect(parseRoute('#/settings?x=1')).toEqual({ kind: '进入', tab: '设置' })
    expect(parseRoute('#/agent/alpha001/')).toEqual({ kind: '智能体', id: 'alpha001' })
  })

  it('answers null for an empty, unknown or malformed hash', () => {
    for (const hash of ['', '#', '#/', '#/nope', '#/constructor', '#/FLOWS', '#/agent', '#/agent/', '#/agent/a/b',
      '#/agent/has space', '#/agent/%2e%2e', `#/agent/${'x'.repeat(65)}`]) {
      expect(parseRoute(hash), hash).toBeNull()
    }
  })
})
