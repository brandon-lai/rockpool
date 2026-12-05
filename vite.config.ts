import { readFile } from 'node:fs/promises';
import { defineConfig, type Plugin } from 'vite';

/**
 * The shaders ship as text. In production builds, drop their comments and
 * indentation. Whitespace is only removed beside single-character punctuation,
 * so the token stream the GPU compiles is unchanged. Dev keeps the readable
 * source, so compile errors point at real lines.
 */
function minifyWgsl(): Plugin {
  return {
    name: 'minify-wgsl',
    apply: 'build',
    enforce: 'pre',
    async load(id) {
      const [file, query] = id.split('?');
      if (!file.endsWith('.wgsl') || query !== 'raw') return;
      const source = await readFile(file, 'utf8');
      const min = source
        .split('\n')
        .map((line) => line.replace(/\/\/.*$/, '').trim())
        .filter(Boolean)
        .join('\n')
        .replace(/[ \t]+/g, ' ')
        .replace(/\s*([{}()[\];,:])\s*/g, '$1');
      return `export default ${JSON.stringify(min + '\n')};`;
    },
  };
}

export default defineConfig({
  plugins: [minifyWgsl()],
});
