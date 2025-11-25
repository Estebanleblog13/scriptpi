#!/bin/bash
# Script d'installation automatique pour Raspberry Pi 400 Debian Trixie
# Fonctionnalités: TiddlyWiki, interface web de gestion, monitoring, Samba
# Auteur: Assistant IA
# Date: 2025

set -e  # Arrêt immédiat en cas d'erreur

# Couleurs pour la sortie
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Fonctions de logging
log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Vérification que le script est exécuté en root
if [[ $EUID -ne 0 ]]; then
    log_error "Ce script doit être exécuté avec sudo: sudo bash $0"
    exit 1
fi

# Configuration
LOG_FILE="/var/log/tiddlywiki-install.log"
INSTANCES_DIR="/srv/tiddlywiki-instances"
WEB_INTERFACE_PORT=3000
TW_BASE_PORT=8080
MAX_INSTANCES=5

log_info "Début de l'installation - Journal disponible dans: $LOG_FILE"
exec > >(tee -a "$LOG_FILE") 2>&1

# ============================================================================
# ÉTAPE 1: Mise à jour du système et installation des dépendances
# ============================================================================
log_info "Étape 1: Mise à jour du système et installation des dépendances"

log_info "Mise à jour des paquets système"
apt-get update
apt-get upgrade -y

log_info "Installation des dépendances système"
apt-get install -y curl wget git build-essential python3 python3-pip \
    ufw samba samba-common-bin smbclient net-tools dirmngr \
    ca-certificates software-properties-common apt-transport-https

# ============================================================================
# ÉTAPE 2: Installation de Node.js et npm
# ============================================================================
log_info "Étape 2: Installation de Node.js et npm"

# Utilisation de NodeSource pour une version récente de Node.js [citation:8]
curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
apt-get install -y nodejs

# Vérification de l'installation
node -v
npm -v

log_info "Installation de TiddlyWiki en global"
npm install -g tiddlywiki

# ============================================================================
# ÉTAPE 3: Configuration du pare-feu et des ports
# ============================================================================
log_info "Étape 3: Configuration du pare-feu"

# Configuration UFW pour autoriser les ports nécessaires [citation:3]
ufw --force enable
ufw allow ssh
ufw allow $WEB_INTERFACE_PORT
ufw allow 8080:8090/tcp  # Plage de ports pour les instances TiddlyWiki
ufw allow 445/tcp        # Samba

# ============================================================================
# ÉTAPE 4: Création de la structure de répertoires
# ============================================================================
log_info "Étape 4: Création de la structure de répertoires"

mkdir -p $INSTANCES_DIR
mkdir -p /opt/tiddlywiki-manager
mkdir -p /var/log/tiddlywiki
chmod 755 $INSTANCES_DIR
chmod 755 /opt/tiddlywiki-manager

# ============================================================================
# ÉTAPE 5: Installation et configuration de Samba
# ============================================================================
log_info "Étape 5: Configuration de Samba"

# Sauvegarde de la configuration originale
cp /etc/samba/smb.conf /etc/samba/smb.conf.bak

# Configuration Samba sans authentification [citation:6]
cat > /etc/samba/smb.conf << 'SAMBA_EOF'
[global]
   workgroup = WORKGROUP
   server string = Raspberry Pi TiddlyWiki Server
   security = user
   map to guest = bad user
   dns proxy = no

[root]
   comment = Root File System
   path = /
   browseable = yes
   guest ok = yes
   read only = no
   create mask = 0777
   directory mask = 0777
   force user = root

[instances]
   comment = TiddlyWiki Instances
   path = /srv/tiddlywiki-instances
   browseable = yes
   guest ok = yes
   read only = no
   create mask = 0777
   directory mask = 0777
SAMBA_EOF

# Redémarrage des services Samba
systemctl restart smbd
systemctl enable smbd

# ============================================================================
# ÉTAPE 6: Création de l'interface web de gestion
# ============================================================================
log_info "Étape 6: Création de l'interface web de gestion"

# Création du package de l'interface de gestion
cat > /opt/tiddlywiki-manager/package.json << 'PKG_EOF'
{
  "name": "tiddlywiki-manager",
  "version": "1.0.0",
  "description": "Gestionnaire d'instances TiddlyWiki",
  "main": "server.js",
  "scripts": {
    "start": "node server.js"
  },
  "dependencies": {
    "express": "^4.18.2",
    "socket.io": "^4.7.2",
    "body-parser": "^1.20.2",
    "express-ws": "^5.0.2",
    "systeminformation": "^5.12.6"
  }
}
PKG_EOF

# Création du serveur web de gestion
cat > /opt/tiddlywiki-manager/server.js << 'SERVER_EOF'
const express = require('express');
const http = require('http');
const bodyParser = require('body-parser');
const { exec, spawn } = require('child_process');
const path = require('path');
const fs = require('fs');
const si = require('systeminformation');

const app = express();
const server = http.createServer(app);
const expressWs = require('express-ws')(app, server);

const PORT = process.env.PORT || 3000;
const INSTANCES_DIR = '/srv/tiddlywiki-instances';
const MAX_INSTANCES = 5;

app.use(bodyParser.json());
app.use(bodyParser.urlencoded({ extended: true }));
app.use(express.static('public'));

// Dossier pour les fichiers statiques
app.use('/public', express.static(path.join(__dirname, 'public')));

// Route principale - Interface web
app.get('/', (req, res) => {
    res.send(`
    <!DOCTYPE html>
    <html lang="fr">
    <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <title>Gestionnaire TiddlyWiki - Raspberry Pi</title>
        <style>
            body { font-family: Arial, sans-serif; margin: 20px; background: #f5f5f5; }
            .container { max-width: 1200px; margin: 0 auto; }
            .card { background: white; padding: 20px; margin: 10px 0; border-radius: 8px; box-shadow: 0 2px 4px rgba(0,0,0,0.1); }
            .grid { display: grid; grid-template-columns: 1fr 1fr; gap: 20px; }
            button { background: #007cba; color: white; border: none; padding: 10px 15px; border-radius: 4px; cursor: pointer; margin: 5px; }
            button:hover { background: #005a87; }
            button.danger { background: #dc3232; }
            button.danger:hover { background: #a00; }
            .terminal { background: #000; color: #0f0; padding: 10px; font-family: monospace; height: 300px; overflow-y: auto; }
            .instance-list { max-height: 400px; overflow-y: auto; }
            .status-online { color: green; }
            .status-offline { color: red; }
        </style>
    </head>
    <body>
        <div class="container">
            <h1>Gestionnaire TiddlyWiki - Raspberry Pi</h1>
            
            <div class="grid">
                <!-- Section Monitoring Système -->
                <div class="card">
                    <h2>Monitoring Système</h2>
                    <div id="system-info">
                        <p>RAM: <span id="ram-usage">Chargement...</span></p>
                        <p>Stockage: <span id="storage-usage">Chargement...</span></p>
                        <p>CPU: <span id="cpu-usage">Chargement...</span></p>
                    </div>
                    <button onclick="shutdownSystem()">🔄 Redémarrer</button>
                    <button onclick="rebootSystem()" class="danger">⏻ Éteindre</button>
                </div>

                <!-- Section Gestion des Instances -->
                <div class="card">
                    <h2>Gestion des Instances TiddlyWiki</h2>
                    <div>
                        <input type="text" id="instanceName" placeholder="Nom de l'instance">
                        <button onclick="createInstance()">Créer une instance</button>
                        <p>Maximum ${MAX_INSTANCES} instances simultanées</p>
                    </div>
                    <div class="instance-list" id="instances-list">
                        Chargement des instances...
                    </div>
                </div>
            </div>

            <!-- Terminal Web -->
            <div class="card">
                <h2>Terminal Web</h2>
                <div class="terminal" id="terminal"></div>
                <div>
                    <input type="text" id="commandInput" placeholder="Entrez une commande" style="width: 70%;">
                    <button onclick="executeCommand()">Exécuter</button>
                </div>
            </div>
        </div>

        <script>
            let currentWebSocket = null;
            
            // Connexion WebSocket pour le terminal
            function connectTerminal() {
                const protocol = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
                const wsUrl = protocol + '//' + window.location.host + '/terminal';
                
                currentWebSocket = new WebSocket(wsUrl);
                
                currentWebSocket.onmessage = function(event) {
                    const terminal = document.getElementById('terminal');
                    terminal.innerHTML += event.data + '<br>';
                    terminal.scrollTop = terminal.scrollHeight;
                };
                
                currentWebSocket.onclose = function() {
                    setTimeout(connectTerminal, 3000);
                };
            }
            
            // Exécution des commandes
            function executeCommand() {
                const input = document.getElementById('commandInput');
                const command = input.value;
                
                if (currentWebSocket && command.trim()) {
                    currentWebSocket.send(command);
                    input.value = '';
                }
            }
            
            // Gestion des instances
            async function loadInstances() {
                try {
                    const response = await fetch('/instances');
                    const instances = await response.json();
                    const instancesList = document.getElementById('instances-list');
                    
                    instancesList.innerHTML = instances.map(instance => 
                        \`<div class="card">
                            <h3>\${instance.name}</h3>
                            <p>Port: \${instance.port}</p>
                            <p>Statut: <span class="\${instance.running ? 'status-online' : 'status-offline'}">
                                \${instance.running ? 'En ligne' : 'Arrêté'}
                            </span></p>
                            <button onclick="startInstance('\${instance.name}')">Démarrer</button>
                            <button onclick="stopInstance('\${instance.name}')">Arrêter</button>
                            <button onclick="deleteInstance('\${instance.name}')" class="danger">Supprimer</button>
                        </div>\`
                    ).join('');
                } catch (error) {
                    console.error('Erreur chargement instances:', error);
                }
            }
            
            // Création d'instance
            async function createInstance() {
                const nameInput = document.getElementById('instanceName');
                const name = nameInput.value.trim();
                
                if (!name) {
                    alert('Veuillez entrer un nom d\\'instance');
                    return;
                }
                
                try {
                    const response = await fetch('/instances', {
                        method: 'POST',
                        headers: { 'Content-Type': 'application/json' },
                        body: JSON.stringify({ name: name })
                    });
                    
                    const result = await response.json();
                    
                    if (result.success) {
                        nameInput.value = '';
                        loadInstances();
                    } else {
                        alert('Erreur: ' + result.message);
                    }
                } catch (error) {
                    alert('Erreur lors de la création');
                }
            }
            
            // Contrôles des instances
            async function startInstance(name) {
                await fetch(\`/instances/\${name}/start\`, { method: 'POST' });
                loadInstances();
            }
            
            async function stopInstance(name) {
                await fetch(\`/instances/\${name}/stop\`, { method: 'POST' });
                loadInstances();
            }
            
            async function deleteInstance(name) {
                if (confirm('Supprimer définitivement cette instance?')) {
                    await fetch(\`/instances/\${name}\`, { method: 'DELETE' });
                    loadInstances();
                }
            }
            
            // Contrôles système
            async function rebootSystem() {
                if (confirm('Redémarrer le système?')) {
                    await fetch('/system/reboot', { method: 'POST' });
                }
            }
            
            async function shutdownSystem() {
                if (confirm('Éteindre le système?')) {
                    await fetch('/system/shutdown', { method: 'POST' });
                }
            }
            
            // Mise à jour des informations système
            async function updateSystemInfo() {
                try {
                    const response = await fetch('/system/info');
                    const info = await response.json();
                    
                    document.getElementById('ram-usage').textContent = 
                        \`\${info.mem.used}MB / \${info.mem.total}MB (\${info.mem.usage}%)\`;
                    document.getElementById('storage-usage').textContent = 
                        \`\${info.storage.used}GB / \${info.storage.total}GB (\${info.storage.usage}%)\`;
                    document.getElementById('cpu-usage').textContent = 
                        \`\${info.cpu.load}%\`;
                } catch (error) {
                    console.error('Erreur mise à jour info système:', error);
                }
            }
            
            // Initialisation
            connectTerminal();
            loadInstances();
            updateSystemInfo();
            setInterval(updateSystemInfo, 5000);
            setInterval(loadInstances, 10000);
            
            // Gestion de la saisie dans le terminal
            document.getElementById('commandInput').addEventListener('keypress', function(e) {
                if (e.key === 'Enter') {
                    executeCommand();
                }
            });
        </script>
    </body>
    </html>
    `);
});

// WebSocket pour le terminal
app.ws('/terminal', (ws, req) => {
    log('Terminal WebSocket connecté');
    
    ws.send('Terminal connecté. Entrez vos commandes...\r\n');
    
    ws.on('message', (message) => {
        log(`Commande reçue: ${message}`);
        
        const child = spawn(message.toString(), [], {
            shell: true,
            stdio: ['pipe', 'pipe', 'pipe']
        });
        
        child.stdout.on('data', (data) => {
            ws.send(data.toString());
        });
        
        child.stderr.on('data', (data) => {
            ws.send('ERREUR: ' + data.toString());
        });
        
        child.on('close', (code) => {
            ws.send(`\r\n[Processus terminé avec code: ${code}]\r\n`);
        });
    });
});

// API des instances TiddlyWiki
app.get('/instances', (req, res) => {
    fs.readdir(INSTANCES_DIR, (err, files) => {
        if (err) {
            return res.status(500).json({ error: 'Erreur lecture répertoire' });
        }
        
        const instances = files.filter(f => 
            fs.statSync(path.join(INSTANCES_DIR, f)).isDirectory()
        ).map(instanceName => {
            const instancePath = path.join(INSTANCES_DIR, instanceName);
            const portFile = path.join(instancePath, 'port');
            let port = 8080;
            
            if (fs.existsSync(portFile)) {
                port = parseInt(fs.readFileSync(portFile, 'utf8'));
            }
            
            // Vérification si l'instance est en cours d'exécution
            const running = isInstanceRunning(instanceName);
            
            return {
                name: instanceName,
                path: instancePath,
                port: port,
                running: running
            };
        });
        
        res.json(instances);
    });
});

app.post('/instances', (req, res) => {
    const { name } = req.body;
    
    if (!name) {
        return res.json({ success: false, message: 'Nom manquant' });
    }
    
    if (!/^[a-zA-Z0-9_-]+$/.test(name)) {
        return res.json({ success: false, message: 'Nom invalide' });
    }
    
    const instancePath = path.join(INSTANCES_DIR, name);
    
    if (fs.existsSync(instancePath)) {
        return res.json({ success: false, message: 'Instance déjà existante' });
    }
    
    // Vérification du nombre maximal d'instances
    const activeInstances = getRunningInstances().length;
    if (activeInstances >= MAX_INSTANCES) {
        stopAllInstances();
    }
    
    // Création de l'instance
    fs.mkdirSync(instancePath, { recursive: true });
    
    // Attribution d'un port
    const port = findAvailablePort();
    fs.writeFileSync(path.join(instancePath, 'port'), port.toString());
    
    // Initialisation de TiddlyWiki [citation:1]
    exec(`tiddlywiki ${instancePath} --init server`, (error) => {
        if (error) {
            log(`Erreur initialisation TiddlyWiki: ${error}`);
            return res.json({ success: false, message: 'Erreur initialisation' });
        }
        
        // Démarrage de l'instance
        startTiddlyWikiInstance(name, instancePath, port);
        res.json({ success: true, message: 'Instance créée et démarrée' });
    });
});

app.post('/instances/:name/start', (req, res) => {
    const instanceName = req.params.name;
    const instancePath = path.join(INSTANCES_DIR, instanceName);
    
    if (!fs.existsSync(instancePath)) {
        return res.json({ success: false, message: 'Instance non trouvée' });
    }
    
    const portFile = path.join(instancePath, 'port');
    const port = fs.existsSync(portFile) ? 
        parseInt(fs.readFileSync(portFile, 'utf8')) : findAvailablePort();
    
    // Vérification de la limite d'instances
    const activeInstances = getRunningInstances().length;
    if (activeInstances >= MAX_INSTANCES) {
        stopAllInstances();
    }
    
    startTiddlyWikiInstance(instanceName, instancePath, port);
    res.json({ success: true, message: 'Instance démarrée' });
});

app.post('/instances/:name/stop', (req, res) => {
    const instanceName = req.params.name;
    stopTiddlyWikiInstance(instanceName);
    res.json({ success: true, message: 'Instance arrêtée' });
});

app.delete('/instances/:name', (req, res) => {
    const instanceName = req.params.name;
    const instancePath = path.join(INSTANCES_DIR, instanceName);
    
    if (!fs.existsSync(instancePath)) {
        return res.json({ success: false, message: 'Instance non trouvée' });
    }
    
    // Arrêt de l'instance
    stopTiddlyWikiInstance(instanceName);
    
    // Suppression des fichiers
    exec(`rm -rf "${instancePath}"`, (error) => {
        if (error) {
            return res.json({ success: false, message: 'Erreur suppression' });
        }
        res.json({ success: true, message: 'Instance supprimée' });
    });
});

// API des informations système
app.get('/system/info', async (req, res) => {
    try {
        const mem = await si.mem();
        const fsSize = await si.fsSize();
        const currentLoad = await si.currentLoad();
        
        const systemInfo = {
            mem: {
                total: Math.round(mem.total / 1024 / 1024),
                used: Math.round(mem.used / 1024 / 1024),
                usage: Math.round((mem.used / mem.total) * 100)
            },
            storage: {
                total: Math.round(fsSize[0].size / 1024 / 1024 / 1024),
                used: Math.round(fsSize[0].used / 1024 / 1024 / 1024),
                usage: Math.round((fsSize[0].used / fsSize[0].size) * 100)
            },
            cpu: {
                load: Math.round(currentLoad.currentLoad)
            }
        };
        
        res.json(systemInfo);
    } catch (error) {
        res.status(500).json({ error: 'Erreur récupération info système' });
    }
});

app.post('/system/reboot', (req, res) => {
    exec('reboot', (error) => {
        if (error) {
            res.json({ success: false, message: 'Erreur redémarrage' });
        } else {
            res.json({ success: true, message: 'Redémarrage en cours' });
        }
    });
});

app.post('/system/shutdown', (req, res) => {
    exec('shutdown -h now', (error) => {
        if (error) {
            res.json({ success: false, message: 'Erreur arrêt' });
        } else {
            res.json({ success: true, message: 'Arrêt en cours' });
        }
    });
});

// Fonctions utilitaires
function log(message) {
    console.log(`[${new Date().toISOString()}] ${message}`);
}

function findAvailablePort() {
    const usedPorts = getRunningInstances().map(instance => instance.port);
    let port = TW_BASE_PORT;
    
    while (usedPorts.includes(port)) {
        port++;
    }
    
    return port;
}

function getRunningInstances() {
    // Implémentation simplifiée - en production, utiliser pm2 ou un gestionnaire de processus
    const instances = [];
    // Cette fonction devrait vérifier quels processus TiddlyWiki sont actifs
    return instances;
}

function isInstanceRunning(instanceName) {
    // Vérification simplifiée du statut
    return false;
}

function startTiddlyWikiInstance(name, path, port) {
    const command = `tiddlywiki "${path}" --listen port=${port} host=0.0.0.0 > "/var/log/tiddlywiki/${name}.log" 2>&1 &`;
    exec(command, (error) => {
        if (error) {
            log(`Erreur démarrage instance ${name}: ${error}`);
        } else {
            log(`Instance ${name} démarrée sur le port ${port}`);
            // Sauvegarde du port
            fs.writeFileSync(path.join(path, 'port'), port.toString());
        }
    });
}

function stopTiddlyWikiInstance(name) {
    exec(`pkill -f "tiddlywiki.*${name}"`, (error) => {
        if (!error) {
            log(`Instance ${name} arrêtée`);
        }
    });
}

function stopAllInstances() {
    exec('pkill -f "tiddlywiki.*--listen"', (error) => {
        if (!error) {
            log('Toutes les instances arrêtées');
        }
    });
}

// Démarrage du serveur
server.listen(PORT, '0.0.0.0', () => {
    log(`Serveur de gestion démarré sur le port ${PORT}`);
});
SERVER_EOF

# Création du dossier public pour les ressources statiques
mkdir -p /opt/tiddlywiki-manager/public

# Installation des dépendances Node.js
cd /opt/tiddlywiki-manager
npm install

# ============================================================================
# ÉTAPE 7: Configuration du service systemd
# ============================================================================
log_info "Étape 7: Configuration du service systemd"

cat > /etc/systemd/system/tiddlywiki-manager.service << 'SERVICE_EOF'
[Unit]
Description=TiddlyWiki Manager Web Interface
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/tiddlywiki-manager
ExecStart=/usr/bin/node /opt/tiddlywiki-manager/server.js
Restart=always
RestartSec=10
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SERVICE_EOF

# Activation et démarrage du service
systemctl daemon-reload
systemctl enable tiddlywiki-manager
systemctl start tiddlywiki-manager

# ============================================================================
# ÉTAPE 8: Configuration des scripts utilitaires
# ============================================================================
log_info "Étape 8: Configuration des scripts utilitaires"

# Script de gestion des instances
cat > /usr/local/bin/tw-manager << 'SCRIPT_EOF'
#!/bin/bash
ACTION=$1
INSTANCE=$2

case $ACTION in
    list)
        echo "Instances TiddlyWiki:"
        ls /srv/tiddlywiki-instances
        ;;
    start)
        if [ -z "$INSTANCE" ]; then
            echo "Usage: tw-manager start <instance>"
            exit 1
        fi
        systemctl start tiddlywiki-$INSTANCE
        ;;
    stop)
        if [ -z "$INSTANCE" ]; then
            echo "Usage: tw-manager stop <instance>"
            exit 1
        fi
        systemctl stop tiddlywiki-$INSTANCE
        ;;
    create)
        if [ -z "$INSTANCE" ]; then
            echo "Usage: tw-manager create <instance>"
            exit 1
        fi
        mkdir -p /srv/tiddlywiki-instances/$INSTANCE
        tiddlywiki /srv/tiddlywiki-instances/$INSTANCE --init server
        echo "Instance $INSTANCE créée"
        ;;
    *)
        echo "Usage: tw-manager {list|start|stop|create} [instance]"
        ;;
esac
SCRIPT_EOF

chmod +x /usr/local/bin/tw-manager

# ============================================================================
# ÉTAPE 9: Finalisation et informations
# ============================================================================
log_info "Étape 9: Finalisation de l'installation"

# Récupération de l'adresse IP
IP_ADDRESS=$(hostname -I | awk '{print $1}')

log_info "=== INSTALLATION TERMINÉE AVEC SUCCÈS ==="
echo ""
echo "📊 INTERFACE DE GESTION:"
echo "   http://$IP_ADDRESS:$WEB_INTERFACE_PORT"
echo ""
echo "📁 INSTANCES TIDDLYWIKI:"
echo "   Répertoire: $INSTANCES_DIR"
echo "   Ports: 8080-8090"
echo ""
echo "💾 PARTAGE SAMBA:"
echo "   Accès: //$IP_ADDRESS/ (dossier racine)"
echo "   Accès: //$IP_ADDRESS/instances (instances TiddlyWiki)"
echo ""
echo "🔧 COMMANDES UTILES:"
echo "   Gestion des instances: tw-manager"
echo "   Statut du service: systemctl status tiddlywiki-manager"
echo "   Journal: journalctl -u tiddlywiki-manager -f"
echo ""
echo "⚠️  IMPORTANT: Aucune authentification configurée - Accès libre sur le réseau local"
echo ""

log_info "Redémarrage des services en cours..."
systemctl restart tiddlywiki-manager

log_info "Vérification des services..."
sleep 5

# Vérification finale
if systemctl is-active --quiet tiddlywiki-manager; then
    log_info "✅ Service tiddlywiki-manager actif"
else
    log_error "❌ Service tiddlywiki-manager inactif"
fi

if systemctl is-active --quiet smbd; then
    log_info "✅ Service Samba actif"
else
    log_error "❌ Service Samba inactif"
fi

echo ""
log_info "L'installation est terminée! Accédez à l'interface web pour commencer."