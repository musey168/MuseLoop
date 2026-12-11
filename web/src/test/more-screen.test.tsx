import { afterEach, describe, expect, it, vi } from 'vitest'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { MoreScreen, type MoreItem } from '../components/mobile/MoreScreen'

afterEach(cleanup)

const ITEMS: MoreItem[] = [
  { key: 'agents', label: 'Sessions', description: 'Spawn and manage sessions', icon: null },
  { key: 'profiles', label: 'Profiles', icon: null },
  { key: 'flows', label: 'Flows', icon: null },
]

describe('MoreScreen', () => {
  it('lists exactly the items it is given, with their descriptions', () => {
    render(<MoreScreen items={ITEMS} locked={false} onNavigate={() => {}} />)
    const rows = screen.getAllByRole('button')
    expect(rows).toHaveLength(3)
    expect(rows[0]).toHaveTextContent('会话')
    expect(rows[0]).toHaveTextContent('会话')
    expect(rows[2]).toHaveTextContent('定时任务')
  })

  it('opens the tapped item', () => {
    const onNavigate = vi.fn()
    render(<MoreScreen items={ITEMS} locked={false} onNavigate={onNavigate} />)
    fireEvent.click(screen.getByRole('button', { name: /配置档案/ }))
    expect(onNavigate).toHaveBeenCalledWith('profiles')
  })

  it('refuses while the nav lock is held', () => {
    const onNavigate = vi.fn()
    render(<MoreScreen items={ITEMS} locked onNavigate={onNavigate} />)
    const row = screen.getByRole('button', { name: /定时任务/ })
    expect(row).toHaveAttribute('请先完成或取消当前正在进行的保存', 'true')
    fireEvent.click(row)
    expect(onNavigate).not.toHaveBeenCalled()
  })
})
