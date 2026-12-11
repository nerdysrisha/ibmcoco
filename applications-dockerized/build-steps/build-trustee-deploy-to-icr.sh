# ---------- 1. Check the 4 images are on env2 ----------
docker images "nerdysrisha/trustee-*"
# only if any are missing (needs Docker Hub access from env2):
# docker pull nerdysrisha/trustee-kbs-grpc-as:v1
# docker pull nerdysrisha/trustee-coco-as-grpc:v1
# docker pull nerdysrisha/trustee-rvps:v1
# docker pull nerdysrisha/trustee-openssl:v1

# ---------- 2. Tag for ICR ----------
docker tag nerdysrisha/trustee-kbs-grpc-as:v1  <ICR_HOST>/<NAMESPACE>/trustee-kbs-grpc-as:v1
docker tag nerdysrisha/trustee-coco-as-grpc:v1 <ICR_HOST>/<NAMESPACE>/trustee-coco-as-grpc:v1
docker tag nerdysrisha/trustee-rvps:v1         <ICR_HOST>/<NAMESPACE>/trustee-rvps:v1
docker tag nerdysrisha/trustee-openssl:v1      <ICR_HOST>/<NAMESPACE>/trustee-openssl:v1

# ---------- 3. Push to ICR ----------
docker push <ICR_HOST>/<NAMESPACE>/trustee-kbs-grpc-as:v1
docker push <ICR_HOST>/<NAMESPACE>/trustee-coco-as-grpc:v1
docker push <ICR_HOST>/<NAMESPACE>/trustee-rvps:v1
docker push <ICR_HOST>/<NAMESPACE>/trustee-openssl:v1

# ---------- 4. Check ICR has all 4 ----------
ibmcloud cr image-list --restrict <NAMESPACE> | grep trustee

# ---------- 5. New certificate (new names, covers the in-cluster name) ----------
mkdir -p ~/trustee-cert && cd ~/trustee-cert
openssl req -x509 -nodes -days 365 -newkey rsa:2048 -keyout trustee-k8s-key.pem -out trustee-k8s-cert.pem -subj "/CN=trustee-kbs" -addext "subjectAltName=DNS:trustee-kbs,DNS:trustee-kbs.intgpoc,DNS:trustee-kbs.intgpoc.svc,DNS:trustee-kbs.intgpoc.svc.cluster.local,DNS:localhost,IP:127.0.0.1"
openssl x509 -in trustee-k8s-cert.pem -noout -ext subjectAltName

# ---------- 6. Copy of the KBS config pointing at the new cert (original stays untouched) ----------
cd <COMPOSE_DIR> && git pull
cp <COMPOSE_DIR>/kbs/config/docker-compose/kbs-config.toml ~/trustee-cert/kbs-config.toml
sed -i 's#/opt/confidential-containers/kbs/user-keys/poc-tls-key.pem#/opt/confidential-containers/kbs/tls/trustee-k8s-key.pem#; s#/opt/confidential-containers/kbs/user-keys/poc-tls-cert.pem#/opt/confidential-containers/kbs/tls/trustee-k8s-cert.pem#' ~/trustee-cert/kbs-config.toml
grep -E "insecure_http|private_key|certificate" ~/trustee-cert/kbs-config.toml

# ---------- 7. ConfigMap with the 4 config files ----------
kubectl create configmap trustee-config -n intgpoc \
  --from-file=kbs-config.toml=$HOME/trustee-cert/kbs-config.toml \
  --from-file=<COMPOSE_DIR>/kbs/config/docker-compose/as-config.json \
  --from-file=<COMPOSE_DIR>/kbs/config/docker-compose/rvps.json \
  --from-file=<COMPOSE_DIR>/kbs/config/docker-compose/setup.sh

# ---------- 8. Secret with the cert and key (used by the KBS) ----------
kubectl create secret generic trustee-tls -n intgpoc \
  --from-file=$HOME/trustee-cert/trustee-k8s-cert.pem \
  --from-file=$HOME/trustee-cert/trustee-k8s-key.pem

# ---------- 9. ConfigMap with the cert only (public part, so cdhmock can trust Trustee) ----------
kubectl create configmap trustee-ca -n intgpoc \
  --from-file=$HOME/trustee-cert/trustee-k8s-cert.pem

# ---------- 10. Confirm everything exists ----------
kubectl get configmap,secret -n intgpoc | grep trustee



apiVersion: apps/v1
kind: Deployment
metadata:
  name: trustee
  namespace: intgpoc
spec:
  replicas: 1
  selector:
    matchLabels:
      app: trustee
  template:
    metadata:
      labels:
        app: trustee
    spec:
      # kbs calls "as" and "rvps" by name (as in docker compose).
      # In one pod they share localhost, so we point those names to 127.0.0.1.
      hostAliases:
        - ip: "127.0.0.1"
          hostnames: ["as", "rvps"]

      # Runs once before the others: copies the KBS config and generates the keys and admin-token.
      initContainers:
        - name: setup
          image: <ICR_HOST>/<NAMESPACE>/trustee-openssl:v1
          command: ["/bin/ash", "-c"]
          args:
            - cp /config/kbs-config.toml /opt/confidential-containers/kbs/user-keys/kbs-config.toml && /bin/ash /config/setup.sh
          volumeMounts:
            - name: keys
              mountPath: /opt/confidential-containers/kbs/user-keys
            - name: config
              mountPath: /config

      containers:
        # KBS: the key broker, https on 8080 (cert from the trustee-tls Secret)
        - name: kbs
          image: <ICR_HOST>/<NAMESPACE>/trustee-kbs-grpc-as:v1
          command: ["/usr/local/bin/kbs", "--config-file", "/opt/confidential-containers/kbs/user-keys/kbs-config.toml"]
          ports:
            - containerPort: 8080
          volumeMounts:
            - name: kbs-data
              mountPath: /opt/confidential-containers/kbs
            - name: keys
              mountPath: /opt/confidential-containers/kbs/user-keys
            - name: tls
              mountPath: /opt/confidential-containers/kbs/tls
              readOnly: true

        # AS: the attestation service, 50004 (inside the pod only)
        - name: as
          image: <ICR_HOST>/<NAMESPACE>/trustee-coco-as-grpc:v1
          command: ["grpc-as", "--socket", "0.0.0.0:50004", "--config-file", "/etc/as-config.json"]
          volumeMounts:
            - name: config
              mountPath: /etc/as-config.json
              subPath: as-config.json
            - name: keys
              mountPath: /opt/confidential-containers/kbs/user-keys
            - name: as-data
              mountPath: /opt/confidential-containers/attestation-service
            - name: as-storage
              mountPath: /var/lib/attestation-service

        # RVPS: reference values, 50003 (inside the pod only)
        - name: rvps
          image: <ICR_HOST>/<NAMESPACE>/trustee-rvps:v1
          command: ["rvps", "--address", "0.0.0.0:50003"]
          volumeMounts:
            - name: config
              mountPath: /etc/rvps.json
              subPath: rvps.json
            - name: rvps-data
              mountPath: /opt/confidential-containers/attestation-service/reference_values

      volumes:
        - name: config            # the 4 config files (ConfigMap trustee-config)
          configMap:
            name: trustee-config
        - name: tls               # cert and key for https (Secret trustee-tls)
          secret:
            secretName: trustee-tls
            defaultMode: 0444
        - name: keys              # shared by setup, kbs and as: filled by the setup step
          emptyDir: {}
        - name: kbs-data          # KBS storage (secrets and policies live here)
          emptyDir: {}
        - name: as-data
          emptyDir: {}
        - name: as-storage
          emptyDir: {}
        - name: rvps-data
          emptyDir: {}
---
apiVersion: v1
kind: Service
metadata:
  name: trustee-kbs
  namespace: intgpoc
spec:
  selector:
    app: trustee
  ports:
    - port: 8090          # same port as in your docker compose
      targetPort: 8080
	  
	  
	  
kubectl apply -f TrusteeDeployment.yaml

kubectl get pods -n intgpoc -l app=trustee



AFTER THIS WE NEED TO MODIFY THE CDH MOCK TO REMOVE THE DUMMY SECRET AND ACTUALL GO TO TRUSTEE 