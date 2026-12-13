import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { ensureCubeWasm } from './wasm/cubeEngine';
import './styles/app.css';
import App from './App';

// Kick off Rust WASM fetch & streaming compile immediately in parallel with React mount
void ensureCubeWasm();

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
