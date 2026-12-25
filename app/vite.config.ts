import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// envDir stays at its default (app/): the project-root .env holds private keys and must never reach the bundle.
export default defineConfig({ plugins: [react()], server: { port: 5173 } });
