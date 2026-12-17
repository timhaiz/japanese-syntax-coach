import type { Metadata } from 'next'
import Link from 'next/link'

export const metadata: Metadata = {
  title: '日句',
  description: '「日句」已专注提供 iOS 原生应用服务，Web 网页学习端已停用。',
}

export default function HomePage() {
  return (
    <main className="legal-page">
      <div className="brand" style={{ marginBottom: 28 }}>
        <span className="brand-mark">文</span>
        <div>
          <strong>日句</strong>
          <small>iOS 原生应用与后端服务</small>
        </div>
      </div>

      <p className="eyebrow">IOS ONLY</p>
      <h1>Web 学习端已停用</h1>
      <p className="legal-updated">「日句」目前仅通过 iOS 原生客户端提供完整学习、练习、错题复习与订阅服务。</p>

      <section>
        <h2>在 iPhone 上继续学习</h2>
        <p>
          原网页端账号与云端学习进度、错题记录及会员状态保持互通。请在 iPhone 下载并登录「日句」iOS 应用，即可自动同步历史进度。
        </p>
      </section>

      <section>
        <h2>相关页面与合规说明</h2>
        <ul className="legal-list">
          <li><Link href="/support">支持与帮助</Link> — 问题反馈、账号注销与购买同步说明</li>
          <li><Link href="/subscription">会员订阅说明</Link> — Apple App Store 自动续期与取消规则</li>
          <li><Link href="/privacy">隐私政策</Link> — 个人信息收集与保护说明</li>
          <li><Link href="/terms">用户协议</Link> — 服务条款与使用规范</li>
        </ul>
      </section>
    </main>
  )
}
