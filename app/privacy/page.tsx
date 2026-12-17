import type { Metadata } from 'next'
import Link from 'next/link'

export const metadata: Metadata = {
  title: '隐私政策｜日句',
  description: '日句 iOS 应用隐私政策',
}

export default function PrivacyPage() {
  return <main className="legal-page">
    <Link href="/" className="legal-back">‹ 返回首页</Link>
    <p className="eyebrow">PRIVACY POLICY</p>
    <h1>隐私政策</h1>
    <p className="legal-updated">最后更新于 2026 年 12 月 16 日</p>
    <section><h2>1. 适用范围</h2><p>本政策适用于「日句」iOS 应用、网站及相关账号服务。网页端学习功能已停用。</p></section>
    <section>
      <h2>2. 我们处理的信息</h2>
      <p>注册和登录时，我们会处理邮箱地址和 Supabase 账号标识。练习时，我们会保存学习进度、答题记录、错题和复习安排。购买或恢复订阅时，应用会提交 Apple 签名的交易记录供服务器验证。</p>
      <p>当前 iOS 版的练习及例句音频随应用安装，不提供学习资料上传、导入或下载功能。如果你曾在旧版使用自定义语音功能，我们曾处理你上传的练习文本并生成音频。仍保留的相关数据按账号隔离，不用于公开展示。</p>
    </section>
    <section><h2>3. 使用目的</h2><p>这些信息用于登录认证、同步学习进度、提供答题反馈和错题复习、核验会员权益及维护服务安全。开启「到期错题提醒」并允许通知后，应用会按复习安排在本机设置提醒。你可以在「我的」中关闭提醒。我们不会出售个人信息。</p></section>
    <section>
      <h2>4. 第三方服务</h2>
      <p>Supabase 提供认证和数据库服务。Apple 处理购买与订阅，并按其隐私政策处理交易信息。</p>
      <p>部分非选择题在本机判错后，应用会自动向服务器请求复核。会员使用 AI 判分或深度分析时，服务器可能将作答内容、参考答案、提示及相关题干发送给 AI 服务商，用于生成反馈。请勿在答案中填写个人敏感信息。</p>
    </section>
    <section><h2>5. 保存与安全</h2><p>登录凭据保存在设备的系统钥匙串中，待同步的购买记录和离线答案保存在应用沙盒内。云端学习记录按账号隔离保存。我们采取访问控制、服务端鉴权和传输加密等措施，但任何互联网服务都无法保证绝对安全。</p></section>
    <section>
      <h2>6. 你的权利与账号注销</h2>
      <p>打开「我的」，点右上角齿轮进入「账户设置」，选择「删除账号」并确认。注销时会删除该账号及关联的云端学习记录，并清理旧版自定义语音文件。删除账号不会自动取消 Apple 订阅。退订与退款由 Apple 按其规则处理。</p>
      <p>如需查询、更正或删除个人信息，包括旧版保留的练习文本和语音，请通过<Link href="/support">支持页面</Link>联系我们。</p>
    </section>
    <section><h2>7. 儿童使用</h2><p>本服务面向能够独立同意相关条款的用户。未成年人应在监护人同意和陪同下使用。</p></section>
    <p className="legal-links"><Link href="/terms">查看用户协议</Link> · <Link href="/support">支持页面</Link></p>
  </main>
}
