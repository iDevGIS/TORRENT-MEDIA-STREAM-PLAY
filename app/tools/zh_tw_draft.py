"""
Draft Traditional Chinese (Taiwan) rows for strings that translations_zh_tw.py lacks.

    python tools/zh_tw_draft.py      # prints the missing rows; paste them into ZH_TW and check them

Windows only: the characters come from Win32 LCMapStringEx(LCMAP_TRADITIONAL_CHINESE) applied to the Simplified
column, after mainland words are swapped for Taiwan ones (视频 -> 影片, 设置 -> 設定…), then a few characters the
one-to-one mapping gets wrong (后 -> 後, 里 -> 裡, 范 -> 範…) are fixed.
"""
from __future__ import annotations

import ctypes
import os
import sys
from ctypes import wintypes

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from translations import LANGS, T  # noqa: E402
from translations_zh_tw import ZH_TW  # noqa: E402

# mainland word -> Taiwan word, swapped in the Simplified text (longest first)
WORDS = {
 "视频": "影片", "设置": "設定", "屏幕": "螢幕", "文件夹": "資料夾", "文件": "檔案", "网络": "網路", "默认": "預設",
 "信息": "資訊", "软件": "軟體", "音频": "音訊", "鼠标": "滑鼠", "打开": "開啟", "支持": "支援", "质量": "品質",
 "程序": "程式", "服务器": "伺服器", "硬盘": "硬碟", "内存": "記憶體", "加载": "載入", "搜索": "搜尋", "用户": "使用者",
 "链接": "連結", "粘贴": "貼上", "窗口": "視窗", "菜单": "選單", "图标": "圖示", "频道": "頻道", "带宽": "頻寬",
 "比特率": "位元速率", "码率": "位元速率", "分辨率": "解析度", "显卡": "顯示卡", "设备": "裝置", "硬件": "硬體",
 "存储": "儲存", "播放列表": "播放清單", "实时": "即時", "激活": "啟用", "优化": "最佳化", "界面": "介面",
 "运行": "執行", "光标": "游標", "全屏": "全螢幕", "退出全屏": "結束全螢幕", "快捷键": "快速鍵", "复制": "複製",
 "重复": "重複", "恢复": "恢復", "回复": "回覆", "台湾": "台灣", "后台": "背景", "托盘": "系統匣", "通知区域": "通知區域",
 "数据": "資料", "字节": "位元組", "账户": "帳戶", "帐户": "帳戶", "缓存": "快取", "缓冲": "緩衝", "在线": "線上",
 "离线": "離線", "上线": "上線", "导入": "匯入", "导出": "匯出", "扫描": "掃描", "插件": "外掛", "日志": "日誌",
 "宽屏": "寬螢幕", "截图": "截圖", "快照": "快照", "音量": "音量", "声道": "聲道", "立体声": "立體聲", "环绕声": "環繞聲",
 "画质": "畫質", "画中画": "子母畫面", "项目": "專案", "社区": "社群", "性能": "效能", "自定义": "自訂", "重启": "重新啟動", "保存": "儲存", "添加": "新增", "获取": "取得", "点击": "點按", "连接": "連線", "图像": "影像", "滑块": "滑桿", "拖动": "拖曳", "创始人": "創辦人", "帮助": "說明", "运动": "動態", "当前": "目前", "资料库": "媒體庫", "应用": "應用程式", "配置": "設定檔", "%1 位": "%1 位元", "幻灯片": "投影片", "剪贴板": "剪貼簿", "刷新率": "更新率", "滚动": "捲動", "通过 Wi-Fi": "透過 Wi-Fi", "专用网络": "私人網路", "智能体": "AI 代理", "退出": "結束", "右键点击": "按右鍵", "节点": "節點", "关于": "關於", "基于": "基於", "预设": "預設集", "代码": "程式碼", "源码": "原始碼", "调优": "調校", "信号": "訊號", "丢帧": "掉格", "缓冲区": "緩衝區", "发送": "傳送", "副本": "版本", "粘贴链接": "貼上連結", "镜像": "鏡像", "投屏": "投放", "帧": "影格", "字幕文件": "字幕檔", "种子文件": "種子檔", "安装程序": "安裝程式", "卸载": "解除安裝",
 "更新程序": "更新程式", "互联网": "網際網路", "局域网": "區域網路", "路由器": "路由器", "端口": "連接埠", "防火墙": "防火牆",
 "投屏": "投放", "电视": "電視", "遥控": "遙控", "进度条": "進度列", "侧边栏": "側邊欄", "标签": "分頁", "对话框": "對話方塊",
 "地址": "位址", "IP 地址": "IP 位址", "磁盘": "磁碟", "驱动器": "磁碟機", "空间": "空間", "智能": "智慧", "芯片": "晶片",
}
# fixed in the Traditional text: characters the one-to-one mapping gets wrong, a few words, Taiwan quotes
CHARS = {
    "后": "後", "并": "並", "里": "裡", "着": "著", "么": "麼", "臺": "台", "余": "餘", "范": "範", "于": "於",
    "干净": "乾淨", "准确": "準確", "标准": "標準", "制作": "製作", "制造": "製造", "冲突": "衝突", "采用": "採用",
    "頭發": "頭髮", "松開": "鬆開", "回複": "回覆", "恢複": "恢復",
    "線程": "執行緒", "進程": "處理程序", "質量": "品質", "視頻": "影片", "代碼": "程式碼", "源碼": "原始碼",
    "應用程式程式": "應用程式", "“": "「", "”": "」",
}
WHOLE = {"源": "來源"}   # a word alone on a label (SOURCE)


def traditional(s: str) -> str:
    f = ctypes.WinDLL("kernel32").LCMapStringEx
    f.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.LPCWSTR, ctypes.c_int, wintypes.LPWSTR, ctypes.c_int,
                  ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
    buf = ctypes.create_unicode_buffer(len(s) * 2 + 8)
    n = f("zh-TW", 0x04000000, s, len(s), buf, len(buf), None, None, None)
    return buf.value[:n] if n else s


def draft(simplified: str) -> str:
    keys = sorted(WORDS, key=len, reverse=True)
    s = simplified
    for i, a in enumerate(keys):            # private-use marks survive the conversion (a NUL would cut it short)
        s = s.replace(a, chr(0xE000 + i))
    s = traditional(s)
    for i, a in enumerate(keys):
        s = s.replace(chr(0xE000 + i), WORDS[a])
    for a, b in CHARS.items():
        s = s.replace(a, b)
    return WHOLE.get(s, s)


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8")
    col = LANGS.index("zh")
    for src, row in T.items():
        if src not in ZH_TW:
            print(f"    {src!r}: {draft(row[col])!r},")


if __name__ == "__main__":
    main()
