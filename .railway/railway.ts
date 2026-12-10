import { defineRailway, github, postgres, preserve, project, service } from 'railway/iac';

// The GitHub repo Railway deploys from. Pushes to its default branch redeploy whichever
// service's folder changed.
const REPO = 'ryxnseamxn/blog';
// Private repo of client consult pages, kept out of this public one.
const CONSULTS_REPO = 'ryxnseamxn/consults';

export default defineRailway(() => {
  // Managed Postgres; Railway attaches and backs its volume, so none is declared here.
  const db = postgres('postgres');

  const api = service('api', {
    source: github(REPO, { branch: 'master', rootDirectory: 'api' }),
    build: { builder: 'DOCKERFILE', dockerfilePath: 'Dockerfile', watchPatterns: ['/api/**'] },
    healthcheck: '/health',
    healthcheckTimeout: 60,
    deploy: { restartPolicyType: 'ON_FAILURE', restartPolicyMaxRetries: 10 },
    env: {
      // Npgsql can't parse postgres:// URLs; the API converts this one on startup.
      ConnectionStrings__DefaultConnection: db.env.DATABASE_URL,
      // Secret, so it stays out of git: set once with `railway variables --set Admin__ApiKey=...`.
      Admin__ApiKey: preserve(),
    },
  });

  // The Expo web export, served as static files by Caddy.
  const web = service('web', {
    source: github(REPO, { branch: 'master', rootDirectory: 'app' }),
    build: { builder: 'DOCKERFILE', dockerfilePath: 'Dockerfile', watchPatterns: ['/app/**'] },
    healthcheck: '/',
    deploy: { restartPolicyType: 'ON_FAILURE', restartPolicyMaxRetries: 10 },
    env: {
      // Caddy listens here; the generated domain targets the same port.
      PORT: '8080',
      // EXPO_PUBLIC_* are baked into the bundle at build time; the Dockerfile takes them as build args.
      EXPO_PUBLIC_API_BASE_URL: 'https://${{api.RAILWAY_PUBLIC_DOMAIN}}',
      EXPO_PUBLIC_APP_URL: 'https://blog.ryxnseamxn.com',
    },
  });

  // Unlisted consult pages, served by Caddy straight from the private repo.
  const consults = service('consults', {
    source: github(CONSULTS_REPO, { branch: 'main' }),
    build: { builder: 'DOCKERFILE', dockerfilePath: 'Dockerfile' },
    healthcheck: '/health',
    deploy: { restartPolicyType: 'ON_FAILURE', restartPolicyMaxRetries: 10 },
    env: { PORT: '8080' },
  });

  return project('friendsgiving', { resources: [db, api, web, consults] });
});
