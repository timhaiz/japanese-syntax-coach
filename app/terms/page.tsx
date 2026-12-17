import type { Metadata } from 'next'
import Link from 'next/link'

export const metadata: Metadata = {
  title: '用户协议｜日句',
  description: '日句 iOS 应用用户协议',
}

export default function TermsPage() {
  return <main className="legal-page">
    <Link href="/" className="legal-back">‹ 返回首页</Link>
    <p className="eyebrow">TERMS OF USE</p>
    <h1>用户协议</h1>
    <p className="legal-updated">最后更新于 2026 年 12 月 16 日</p>
    <section><h2>1. 服务内容</h2><p>「日句」iOS 应用提供日语语法练习、听写组句、错题复习、学习记录同步和会员功能。练习及例句音频随应用安装，当前版本不提供学习资料上传、导入或下载功能。网页端学习功能已停用。服务内容可能因版本、设备、地区或订阅状态而调整。</p></section>
    <section><h2>2. 账号责任</h2><p>你应妥善保管登录凭据，不得转让、出租或共享账号。发现异常登录时，请及时联系我们。</p></section>
    <section><h2>3. 会员与数字服务</h2><p>会员可联网使用 AI 判分和 AI 深度分析。当前提供月度会员（$0.99/月）和年度会员（$6.59/年），均为自动续期订阅。价格和最终扣款金额以 Apple App Store 购买页面显示为准。付款、续期、退款和取消规则以 Apple 的条款及 App Store 页面为准。删除应用或账号不会自动取消订阅。请在 Apple 账户的订阅设置中管理续期。</p></section>
    <section><h2>4. 合理使用</h2><p>不得滥用接口、批量制造无意义任务、绕过会员限制、攻击服务或尝试访问其他用户的数据。违反本条时，我们可以暂停或终止账号。</p></section>
    <section><h2>5. 免责声明</h2><p>学习内容用于辅助练习，不构成考试、升学、翻译或专业判断保证。因网络、设备、第三方服务或不可抗力造成的中断，我们会在合理范围内恢复服务。</p></section>
    <section><h2>6. 协议变更与终止</h2><p>我们会在协议发生重大变化时更新页面。如需注销，请先联网同步离线答案，再打开「我的」，点右上角齿轮进入「账户设置」，选择「删除账号」并确认。账号删除后无法恢复。</p></section>
    <p className="legal-links"><Link href="/privacy">查看隐私政策</Link> · <Link href="/support">支持页面</Link></p>
  </main>
}
