# CallLink signaling server

Based on [backend-template](https://github.com/md-naimul-hassan/backend-template.git) structure, slimmed for WebRTC Socket.IO signaling.

## Run

```bash
cd server
cp env.example .env
npm install
npm run dev
```

Server: `http://127.0.0.1:3000`  
Health: `GET /api/v1/signaling/health`  
Socket.IO event: `signal` (same Flutter protocol as before)

## Scripts

- `npm run dev` — ts-node-dev
- `npm run build` — compile to `dist/`
- `npm start` — run compiled `dist/server.js`
- `npm run restart` — kill port + `npm run dev`
