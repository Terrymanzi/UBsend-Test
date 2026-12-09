## My Proposed Target Azure Architecture

I have made the following assumptions for my proposed UBsend Azure Migration architecture:

[Proposed Architecture Diagram](<./UBsend%20New%20Az%20Cloud%20Proposed%20Setup%20(Terry).png>)

1. Assumptions and Decisions

- The webapp is a monolinth node runtime project with react as the frontend
- The codebase is hosted and managed using Git and is hosted on GitHub with three tier branches: dev, staging and main
- The CI/CD pipeline triggers are setup to run when ever PR's are merged into main, for production security I presume that no one can push directly or merge without atleast PR reviews from all the engineers on the team!
- The target deployement CI/CD providers are github actions and azure pipeline
- The web app consists of two containers, i.e: frontend and backend docker containers
- Deployment and provisioning strategy and decisions made:
  1. all code changes are tested, linted and built on every stage from dev, staging to production to catch errors early!
  2. codes that pass the test are built into images using azure key vault key retrieval so no .env files are pushed to the application
  3. clean and successful images then get pushed to azure container registry with github SHA for uniqueness and tracebility
  4. azure pipeline pulls and deploys images into Azure managed Azure Kubernetes Services (AKS) service
  5. AKS deployment is done gradually with k8s probes health monitoring with fallback recovering to previous pods and auto scalling is enabled to meet projected November and December traffic spikes
- The proposed AKS architecture has three replicated environments (dev, staging, and production)
- Each AKS cluster of two namespaces:
  1. UBsend web app Service
  2. UBsend Partner STFP Service
- The storage will be using azure managed postgressql service where stateless k8s pods will be storing their data, I chose this because it offers managed perks like data replication using region and availability zone redudancy and automated backups
- The proposed Azure cloud architecture uses a network topology design of "Hub and Spoke" topology to simplify logging and security monitoring of all the inbound and outboud traffic! with virtual network peering (V-net peering) and subnetting inside the v-net the this cloud networking approach also gives operations and on-premise engineers access to the internal system without exposing the infrastructure to the public internet using managed Azure bastion service

2. What I would need from UBsend before full implementation and deployment

- The tech stack that the web app platform runs on
- The target budget

3. Implementation Workflow for IaC

- I will deploy UBsend's Azure cloud resources and stack in the northeuro region with atleast 2 or 3 availability zones to meet the data location requirement
- I will provision the infrastructure with terraform using Azure providers to cut down uptime and deployments times
- I will use kubectl and kubelet to manage kubernetes cluster
- I will use git to track my code changes
