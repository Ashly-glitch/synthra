const { contextBridge, ipcRenderer } = require('electron');
contextBridge.exposeInMainWorld('bar', {
  send: (name, arg) => ipcRenderer.send('bar', name, arg),
  onState: f => ipcRenderer.on('state', (e, s) => f(s)),
  onFocus: f => ipcRenderer.on('focus-address', () => f())
});
