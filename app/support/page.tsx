import type { Metadata } from 'next'
import Link from 'next/link'

export const metadata: Metadata = {
  title: '支持与帮助｜日句',
  description: '日句 iOS 应用的支持渠道、账号注销、订阅管理与常见问题',
}

const SUPPORT_EMAIL = 'service@niixmiro.com'

export default function SupportPage() {
  return <main className="legal-page">
    <Link href="/" className="legal-back">‹ 返回首页</Link>
    <p className="eyebrow">SUPPORT</p>
    <h1>支持与帮助</h1>
    <p className="legal-updated">最后更新于 2026 年 12 月 16 日</p>
    <section>
      <h2>1. 联系我们</h2>
      <p>遇到问题、想反馈建议，或需要查询、更正、删除你的个人信息，都可以发邮件给我们。</p>
      <div className="legal-contact"><a href={`mailto:${SUPPORT_EMAIL}`}>{SUPPORT_EMAIL}</a><span>点击直接发邮件</span></div>
      <p className="legal-gap">请写明具体问题。涉及账号时，请提供账号邮箱。请不要发送密码、验证码或付款信息。</p>
    </section>
    <section>
      <h2>2. 账号注销</h2>
      <p>请先联网同步离线答案。在「日句」中打开「我的」，点右上角齿轮进入「账户设置」，选择「删除账号」，再点「确认删除账号」。此操作不可撤销，也不会自动取消 Apple 订阅。</p>
      <p>网页端学习功能已停用。如无法登录应用，可发送邮件至 {SUPPORT_EMAIL} 申请删除账号及关联数据。</p>
    </section>
    <section>
      <h2>3. 订阅与购买</h2>
      <ul className="legal-list">
        <li>月度订阅（$0.99/月）与年度订阅（$6.59/年）均通过 Apple App Store 购买。当地价格及币种以购买页面为准。</li>
        <li>在「我的 → 订阅与购买」中可以选择方案、恢复购买或点「管理 Apple 订阅」。</li>
        <li>购买记录同步：购买完成后，应用会把签名交易交给服务器确认。应用会尝试保留待确认购买。同步受阻时，请保留当前设备并联系支持。</li>
        <li>会员状态以服务器确认的结果为准。</li>
      </ul>
      <p>请参考 Apple 的<a href="https://support.apple.com/zh-cn/118428" target="_blank" rel="noreferrer">取消订阅说明</a>和<a href="https://support.apple.com/zh-cn/118223" target="_blank" rel="noreferrer">退款申请说明</a>。</p>
    </section>
    <section>
      <h2>4. 常见问题</h2>
      <ul className="legal-list">
        <li><b>收不到验证码或重置密码邮件？</b>请检查垃圾邮件并确认邮箱拼写。若仍未收到，请联系我们。</li>
        <li><b>学习进度没有同步？</b>请确认登录的是同一个账号，联网后下拉刷新首页。若仍有待同步的答案，请保留当前设备并联系我们。</li>
        <li><b>会员状态没有更新？</b>请确认登录的是购买时使用的日句账号和 Apple 账户。先在「我的 → 订阅与购买」点一次「恢复购买」，再点「刷新会员状态」。若仍未更新，请保留当前设备并联系我们。</li>
        <li><b>对判分有疑问？</b>请将情境名称、题目和你的答案发给我们，便于核对。</li>
      </ul>
    </section>
    <p className="legal-links"><Link href="/privacy">隐私政策</Link> · <Link href="/terms">用户协议</Link> · <Link href="/subscription">会员订阅说明</Link></p>
  </main>
}
