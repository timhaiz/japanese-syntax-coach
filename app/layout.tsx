import './design-tokens.css'
import './globals.css'
import './legal.css'
import type { ReactNode } from 'react'

export const metadata = {
  title: '日句｜iOS 原生应用后端与支持服务',
  description: '「日句」iOS 应用后端接口、隐私政策、用户协议与支持页面。',
  icons: { icon: '/icon.svg', apple: '/icon.svg' },
}

export default function Layout({ children }: { children: ReactNode }) {
  return (
    <html lang="zh-CN">
      <body>{children}</body>
    </html>
  )
}
