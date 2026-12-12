import './design-tokens.css'
import './globals.css'
import './visual-refresh.css'
import './profile.css'
import './header.css'
import './tasks.css'
import './analysis.css'
import './legal.css'
import type {ReactNode} from 'react'
import PwaRegister from './pwa-register'
export const metadata={title:'日句',description:'通过日句学习日语句型，练习造句并复习错题。',manifest:'/manifest.webmanifest',icons:{icon:'/icon.svg',apple:'/icon.svg'}}
export default function Layout({children}:{children:ReactNode}){return <html lang="zh-CN"><body><PwaRegister/>{children}</body></html>}
