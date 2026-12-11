import { afterEach, describe, expect, it, vi } from 'vitest'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { MoreScreen, type MoreItem } from '../components/mobile/MoreScreen'

afterEach(cleanup)

const ITEMS: MoreItem[] = [
  { key: 'agents', label: '会话', description: 'Spawn and manage sessions', icon: null },
  { key: 'profiles', label: '配置档案', icon: null },
  { key: 'flows', label: '定时任务', icon: null },
]

describe('MoreScreen', () => {
  it('lists exactly the items it is given, with their descriptions', () => {
    render(<MoreScreen items={ITEMS} locked={false} onNavigate={() => {}} />)
    const rows = screen.getAllByRole('button')
    expect(rows).toHaveLength(3)
    expect(rows[0]).toHaveTextContent('会话')
    expect(rows[0]).toHaveTextContent('Spawn and manage sessions')
    expect(rows[2]).toHaveTextContent('定时任务')
  })

  it('opens the tapped item', () => {
    const onNavigate = vi.fn()
    render(<MoreScreen items={ITEMS} locked={false} onNavigate={onNavigate} />)
    fireEvent.click(screen.getByRole('button', { name: /Profiles/ }))
    expect(onNavigate).toHaveBeenCalledWith('profiles')
  })

  it('refuses while the nav lock is held', () => {
    const onNavigate = vi.fn()
    render(<MoreScreen items={ITEMS} locked onNavigate={onNavigate} />)
    const row = screen.getByRole('button', { name: /Flows/ })
    expect(row).toHaveAttribute('aria-disabled', 'true')
    fireEvent.click(row)
    expect(onNavigate).not.toHaveBeenCalled()
  })
})
