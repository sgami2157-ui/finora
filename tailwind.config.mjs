import animate from "tailwindcss-animate";

/**
 * Tailwind dipasang bertahap. Preflight DIMATIKAN sampai semua halaman bermigrasi, supaya CSS lama tidak rusak.
 * `content` hanya memindai berkas yang sudah memakai kelas Tailwind (menghindari bentrok dengan nama kelas CSS lama); tambahkan berkas yang dimigrasi ke daftar ini.
 * Seluruh warna memakai token CSS di globals.css (terang + gelap), jadi satu sumber kebenaran.
 */
const rgb = (v) => `rgb(var(${v}) / <alpha-value>)`;
export default {
  darkMode: ["selector", '[data-theme="dark"]'],
  content: [
    "./src/components/ui/**/*.{ts,tsx}", "./src/components/v2/**/*.{ts,tsx}",
    "./src/components/CashflowChart.tsx", "./src/components/BankRecon.tsx", "./src/components/VoidInvoiceButton.tsx", "./src/components/InvoiceModule.tsx",
    "./src/app/**/error.tsx", "./src/app/**/{journal,parties,ledger,products,cash,reports,bank-reconciliation}/page.tsx",
  ],
  corePlugins: { preflight: false },
  theme: {
    extend: {
      colors: {
        canvas: "var(--bg)", surface: "var(--card)", surface2: "var(--card-2)", sidebar: "var(--sidebar)",
        ink: "var(--text)", subtle: "var(--muted)", line: "var(--border)",
        primary: { DEFAULT: rgb("--primary-rgb"), fg: "var(--primary-fg)" },
        success: rgb("--success-rgb"), danger: rgb("--danger-rgb"), warn: rgb("--warn-rgb"),
      },
      borderRadius: { lg: "var(--radius)", md: "calc(var(--radius) - 2px)", sm: "calc(var(--radius) - 4px)", xl: "calc(var(--radius) + 4px)" },
      boxShadow: { card: "var(--shadow)" },
      fontFamily: { sans: ["var(--font-sans)", "system-ui", "-apple-system", "Segoe UI", "Roboto", "sans-serif"] },
      keyframes: {
        "fade-up": { from: { opacity: "0", transform: "translateY(6px)" }, to: { opacity: "1", transform: "none" } },
        "fade-in": { from: { opacity: "0" }, to: { opacity: "1" } },
        shimmer: { "100%": { transform: "translateX(100%)" } },
      },
      animation: { "fade-in": "fade-in .22s ease backwards", "fade-up": "fade-up .35s ease backwards", shimmer: "shimmer 1.6s infinite" },
    },
  },
  plugins: [animate],
};
