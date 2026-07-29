/** @type {import('tailwindcss').Config} */
export default {
  content: ["./index.html", "./src/**/*.{ts,tsx}"],
  theme: {
    extend: {
      colors: {
        navy: {
          DEFAULT: "#1e163c",
          light: "#74777a",
          muted: "#9ca3af",
        },
        brand: {
          teal: "#46afb8",
          "teal-hover": "#38a3a5",
          "teal-light": "#96cfd4",
          "teal-pale": "#9fdce1",
          gold: "#d9a439",
          "gold-light": "#e5c990",
          "gold-pale": "#efe3cb",
          purple: "#A100FF",
        },
      },
      fontFamily: {
        sans: ['"Inter"', "system-ui", "-apple-system", "BlinkMacSystemFont", '"Segoe UI"', "sans-serif"],
      },
    },
  },
  plugins: [],
};
