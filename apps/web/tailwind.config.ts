import type { Config } from 'tailwindcss';

const config: Config = {
  content: ['./src/**/*.{js,ts,jsx,tsx,mdx}'],
  theme: {
    extend: {
      colors: {
        brand: {
          DEFAULT: '#1e3a5f',
          light: '#2c5282',
          dark: '#152a45',
        },
        navy: {
          DEFAULT: '#1e3a5f',
          light: '#2c5282',
          dark: '#152a45',
        },
        warm: {
          white: '#faf8f5',
          cream: '#f3eee6',
        },
        accent: {
          DEFAULT: '#e07a5f',
          light: '#e9957f',
          dark: '#c4654c',
        },
        surface: {
          DEFAULT: '#faf8f5',
          card: '#ffffff',
        },
      },
      fontFamily: {
        sans: ['system-ui', '-apple-system', 'Segoe UI', 'Roboto', 'sans-serif'],
      },
      minHeight: {
        touch: '48px',
      },
      minWidth: {
        touch: '48px',
      },
    },
  },
  plugins: [],
};

export default config;
