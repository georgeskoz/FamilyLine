import nextVitals from 'eslint-config-next/core-web-vitals';

const config = [
  { ignores: ['.next/', 'next-env.d.ts'] },
  ...nextVitals,
  {
    // These prepare code for the React Compiler, which this project doesn't use.
    rules: {
      'react-hooks/purity': 'off',
      'react-hooks/refs': 'off',
      'react-hooks/set-state-in-effect': 'off',
    },
  },
];

export default config;
