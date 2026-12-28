import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    // The compiled tests. None of them touches the network; those that run the command
    // make their git repositories in the system's temporary folder.
    include: ["__tests__/**/*_vitest.res.mjs"],
    coverage: {
      provider: "v8",
      include: ["src/**/*.res.mjs"],
      reportsDirectory: "./coverage",
      reporter: ["text", "html"],
    },
  },
});
