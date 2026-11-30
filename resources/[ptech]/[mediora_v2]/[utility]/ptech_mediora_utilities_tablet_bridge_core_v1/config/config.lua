Config = {
  -- v1との接続先。旧CoreのソースやDBは変更しない。
  LegacyCore = 'ptech_mediora_core',
  Core = 'ptech_mediora_core_v2',
  Medical = 'ptech_mediora_medical',
  Logistics = 'ptech_mediora_logistics',
  -- 既存Coreと同じ外部ガイド。空文字なら入口を無効にする。
  GuideUrl = 'https://peridoll.github.io/NOVILL-TOWN/',
  -- 旧UIと同じ画像参照元。v1固有の画像配置はブリッジ内だけで解決する。
  ImageBase = 'https://raw.githubusercontent.com/Peridoll/P-Tech-Mediora/refs/heads/feature/dev/resources/%5Bptech%5D/%5Bmediora%5D/',
}
