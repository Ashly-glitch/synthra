// Gives the Synthra website its Browser button, the same way the Mac app does.
const { contextBridge, ipcRenderer } = require('electron');
contextBridge.exposeInMainWorld('webkit', { messageHandlers: { synthraBrowser: { postMessage: m => { if (m === 'toggle') ipcRenderer.send('toggle-browser'); } } } });
addEventListener('DOMContentLoaded', () => { const b = document.getElementById('synthra-retry'); if (b) b.addEventListener('click', () => ipcRenderer.send('retry')); });
