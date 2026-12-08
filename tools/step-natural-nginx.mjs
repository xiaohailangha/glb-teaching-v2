// The only mutable production configuration is the existing isolated-trial
// marker. All formal routes, admin routes, certificates and maps stay intact.
export const trialMarker = ['# BEGIN isolated Step trial', '# END isolated Step trial'];
export const trialExactRoutes = ['/api/auth/guided/live', '/api/guided/lesson-review',
  '/api/guided/judge-open', '/api/guided/step-oral',
  '/api/auth/guided/judge-open', '/api/auth/guided/step-oral'];
export const trialAddedRoutes = [['=', '/api/auth/guided/lesson-review'],
  ['=', '/api/auth/guided/address-prefetch'], ['^~', '/api/auth/guided/address-audio/']];
const escape = s => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
export function splitTrialSnippet(text) {
  const [begin,end] = trialMarker;
  if (text.split(begin).length !== 2 || text.split(end).length !== 2) throw Error('Ambiguous trial marker');
  const at=text.indexOf(begin)+begin.length, until=text.indexOf(end);
  if(until<at) throw Error('Invalid trial marker ordering');
  return [text.slice(0,at),text.slice(at,until),text.slice(until)];
}
function addedBlock(modifier,route,closed) {
  if(closed) return `  location ${modifier} ${route} { return 503; }\n`;
  return `  location ${modifier} ${route} {\n`+
    '    proxy_pass http://127.0.0.1:5298;\n'+
    '    proxy_set_header Host $http_host;\n'+
    '    proxy_set_header Origin $http_origin;\n'+
    '    proxy_set_header Sec-Fetch-Site $http_sec_fetch_site;\n'+
    '    proxy_set_header X-Real-IP $remote_addr;\n'+
    '    proxy_set_header X-Forwarded-Proto $scheme;\n'+
    '    proxy_set_header Cookie $http_cookie;\n'+
    '    proxy_set_header Authorization "";\n'+
    '    client_max_body_size 64k;\n'+
    '    proxy_connect_timeout 3s;\n'+
    '    proxy_read_timeout 15s;\n'+
    '    add_header Cache-Control "private, no-store" always;\n'+
    '  }\n';
}
export function addTrialWeatherRoute(original) {
  const [prefix,body,suffix]=splitTrialSnippet(original);
  const route='/api/auth/guided/trial-atmosphere';
  if(original.includes(route))throw Error('Trial weather route already exists');
  return prefix+body+'\n'+addedBlock('=',route,false)+suffix;
}

export const trialWakeRoute = '/api/auth/guided/trial-wake';
export function addTrialWakeRoute(original) {
  const [prefix,body,suffix]=splitTrialSnippet(original);
  if(original.includes(trialWakeRoute))throw Error('Trial wake route already exists');
  const location=addedBlock('=',trialWakeRoute,false).replace('client_max_body_size 64k;',
    'client_max_body_size 128000;\n    client_body_buffer_size 128k;\n    proxy_request_buffering off;');
  return prefix+body+'\n'+location+suffix;
}

export function rewriteTrialSnippet(original,{closed=false}={}) {
  const [prefix,body,suffix]=splitTrialSnippet(original);
  let next=body;
  for(const route of trialExactRoutes) {
    const pattern=new RegExp('^  location = '+escape(route)+' \\{\\n[\\s\\S]*?^  \\}', 'gm');
    const matches=[...next.matchAll(pattern)];
    if(matches.length!==1)throw Error('Expected one trial location: '+route);
    const old=matches[0][0];
    if(!old.includes('proxy_pass http://127.0.0.1:5296;')&&!old.includes('proxy_pass http://127.0.0.1:5298;'))throw Error('Unexpected existing trial upstream');
    let replacement=closed?`  location = ${route} { return 503; }`:old.replace('proxy_pass http://127.0.0.1:5296;','proxy_pass http://127.0.0.1:5298;');
    if(!closed) replacement=replacement.replace(/proxy_read_timeout \d+s;/g,`proxy_read_timeout ${route.endsWith('/live')?'65':'15'}s;`).replace(/proxy_send_timeout \d+s;/g,'proxy_send_timeout 8s;');
    next=next.replace(old,replacement);
  }
  for(const [modifier,route]of trialAddedRoutes) {
    if(next.includes(`location ${modifier} ${route} `)) {
      const pattern=new RegExp('^  location '+escape(modifier)+' '+escape(route)+' \\{\\n[\\s\\S]*?^  \\}', 'gm');
      const matches=[...next.matchAll(pattern)];
      if(matches.length!==1||!matches[0][0].includes('proxy_pass http://127.0.0.1:5298;'))throw Error('Unexpected existing trial route: '+route);
      if(closed)next=next.replace(matches[0][0],addedBlock(modifier,route,true).trimEnd());
    } else next+='\n'+addedBlock(modifier,route,closed);
  }
  if(closed && next.includes(`location = ${trialWakeRoute} `)) {
    const pattern=new RegExp('^  location = '+escape(trialWakeRoute)+' \\{\\n[\\s\\S]*?^  \\}', 'gm');
    const existing=[...next.matchAll(pattern)];
    if(existing.length!==1||!existing[0][0].includes('proxy_pass http://127.0.0.1:5298;'))throw Error('Unexpected existing trial wake route');
    next=next.replace(existing[0][0],addedBlock('=',trialWakeRoute,true).trimEnd());
  }
  const result=prefix+next+suffix;
  const [newPrefix,,newSuffix]=splitTrialSnippet(result);
  if(newPrefix!==prefix||newSuffix!==suffix)throw Error('Non-trial Nginx changed');
  // A regex audio route would lose to the existing ^~ /api/auth/ location.
  if(!result.includes('location ^~ /api/auth/guided/address-audio/'))throw Error('Unsafe nickname audio precedence');
  return result;
}
