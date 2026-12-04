=====================================================================
CoCo POC: build and push images to IBM Container Registry (ICR)
Copy and paste ONE command at a time (not meant to run as a script)

Placeholders to replace:
  <ICR_HOST>    registry address, e.g. de.icr.io (see step 3 to list it)
  <NAMESPACE>   your ICR namespace (see step 4 to list or create it)
  <BASE_IMAGE>  your Artifactory python base image (the 52.xxxxx one)
=====================================================================


---------------------------------------------------------------------
STEP 1. LOG IN TO IBM CLOUD
---------------------------------------------------------------------

# log in (use --sso if your account needs a one-time code)
ibmcloud login --sso

# list resource groups, to find the right one
ibmcloud resource groups

# select the resource group
ibmcloud target -g <RESOURCE_GROUP>

# check who and where you are logged in
ibmcloud target


---------------------------------------------------------------------
STEP 2. CONTAINER REGISTRY PLUGIN
---------------------------------------------------------------------

# check the plugin is installed (look for container-registry)
ibmcloud plugin list

# only if it is missing
ibmcloud plugin install container-registry


---------------------------------------------------------------------
STEP 3. FIND YOUR ICR ADDRESS (REGION)
---------------------------------------------------------------------

# show the registry address you are currently using
ibmcloud cr info

# list all registry regions and their addresses
ibmcloud cr regions

# switch region if needed (example: eu-central)
ibmcloud cr region-set <REGION>


---------------------------------------------------------------------
STEP 4. NAMESPACE
---------------------------------------------------------------------

# list existing namespaces
ibmcloud cr namespace-list

# only if you have none: create one
ibmcloud cr namespace-add <NAMESPACE>


---------------------------------------------------------------------
STEP 5. LOG DOCKER IN TO ICR
---------------------------------------------------------------------

# docker login to ICR using your IBM Cloud login
ibmcloud cr login

# if that fails, login with an API key instead (the user name is literally: iamapikey)
# docker login -u iamapikey -p <IBM_CLOUD_API_KEY> <ICR_HOST>


---------------------------------------------------------------------
STEP 6. FRONTEND (App 2)
---------------------------------------------------------------------

# go to the frontend folder
cd <APPS_DIR>/frontend

# build the image (add --build-arg HTTP_PROXY=... and PIP_INDEX_URL=... if pip needs them)
docker build --build-arg BASE_IMAGE=<BASE_IMAGE> -t app2-frontend:1.0 .

# list local images, to confirm it was built
docker images app2-frontend

# tag it for ICR
docker tag app2-frontend:1.0 <ICR_HOST>/<NAMESPACE>/app2-frontend:1.0

# push it
docker push <ICR_HOST>/<NAMESPACE>/app2-frontend:1.0


---------------------------------------------------------------------
STEP 7. CONFAPP (App 1)
---------------------------------------------------------------------

# go to the confapp folder
cd <APPS_DIR>/confapp

# build the image
docker build --build-arg BASE_IMAGE=<BASE_IMAGE> -t app1-confapp:1.0 .

# list local images, to confirm it was built
docker images app1-confapp

# tag it for ICR
docker tag app1-confapp:1.0 <ICR_HOST>/<NAMESPACE>/app1-confapp:1.0

# push it
docker push <ICR_HOST>/<NAMESPACE>/app1-confapp:1.0


---------------------------------------------------------------------
STEP 8. TRUSTEE IMAGES (4 images, pulled from your Docker Hub, no build)
---------------------------------------------------------------------

# pull all four
docker pull nerdysrisha/trustee-kbs-grpc-as:v1
docker pull nerdysrisha/trustee-coco-as-grpc:v1
docker pull nerdysrisha/trustee-rvps:v1
docker pull nerdysrisha/trustee-openssl:v1

# list them, to confirm
docker images "nerdysrisha/trustee-*"

# tag all four for ICR
docker tag nerdysrisha/trustee-kbs-grpc-as:v1 <ICR_HOST>/<NAMESPACE>/trustee-kbs-grpc-as:v1
docker tag nerdysrisha/trustee-coco-as-grpc:v1 <ICR_HOST>/<NAMESPACE>/trustee-coco-as-grpc:v1
docker tag nerdysrisha/trustee-rvps:v1 <ICR_HOST>/<NAMESPACE>/trustee-rvps:v1
docker tag nerdysrisha/trustee-openssl:v1 <ICR_HOST>/<NAMESPACE>/trustee-openssl:v1

# push all four
docker push <ICR_HOST>/<NAMESPACE>/trustee-kbs-grpc-as:v1
docker push <ICR_HOST>/<NAMESPACE>/trustee-coco-as-grpc:v1
docker push <ICR_HOST>/<NAMESPACE>/trustee-rvps:v1
docker push <ICR_HOST>/<NAMESPACE>/trustee-openssl:v1


---------------------------------------------------------------------
STEP 9. CHECK THE PUSH
---------------------------------------------------------------------

# list every image in your namespace (expect all 6 repositories)
ibmcloud cr image-list --restrict <NAMESPACE>

# show details of one image (digest, size, security status)
ibmcloud cr image-inspect <ICR_HOST>/<NAMESPACE>/app1-confapp:1.0

# check the registry quota and usage
ibmcloud cr quota

# optional: pull one back to prove it works
docker pull <ICR_HOST>/<NAMESPACE>/app2-frontend:1.0



#Save the deployment yaml 

apiVersion: apps/v1
kind: Deployment
metadata:
  name: app2-frontend
  namespace: intgpoc
spec:
  replicas: 1
  selector:
    matchLabels:
      app: app2-frontend
  template:
    metadata:
      labels:
        app: app2-frontend
    spec:
      containers:
        - name: app2-frontend
          image: <ICR_HOST>/<NAMESPACE>/app2-frontend:1.0
          ports:
            - containerPort: 8080
          env:
            - name: APP1_BASE_URL
              value: "http://app1-confapp:8080"
---
apiVersion: v1
kind: Service
metadata:
  name: app2-frontend
  namespace: intgpoc
spec:
  selector:
    app: app2-frontend
  ports:
    - port: 8080
      targetPort: 8080



#apply the yaml 


#then expose as route. 

kubectl apply -n intgpoc -f - <<'EOF'
apiVersion: route.openshift.io/v1
kind: Route
metadata:
  name: app2-frontend
spec:
  to:
    kind: Service
    name: app2-frontend
  port:
    targetPort: 8080
EOF