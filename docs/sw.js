// Only handles notifications. It stores nothing, so app updates always come straight from the site.
addEventListener('install',()=>skipWaiting());addEventListener('activate',e=>e.waitUntil(clients.claim()));
addEventListener('push',e=>{let d={};try{d=e.data.json()}catch{}e.waitUntil(registration.showNotification(d.title||'New bird posted',{body:d.body||'',icon:'icon-192.png',tag:d.tag||d.post,data:d.post||''}))});
addEventListener('notificationclick',e=>{e.notification.close();const post=e.notification.data;e.waitUntil(clients.matchAll({type:'window',includeUncontrolled:true}).then(async l=>{if(!l.length)return clients.openWindow('./#post-'+post);l[0].postMessage({post});return l[0].focus()}))});
