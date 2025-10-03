#!/bin/bash
set -e

# Script to install AWS Load Balancer Controller and ArgoCD after EKS cluster is created

# Change to the script's directory
cd "$(dirname "$0")"

echo "Updating kubeconfig..."
aws eks update-kubeconfig --name $(terraform output -raw cluster_name) --region $(terraform output -raw aws_region)

echo "Installing AWS Load Balancer Controller..."
# Install cert-manager
kubectl apply --validate=false -f https://github.com/jetstack/cert-manager/releases/download/v1.13.0/cert-manager.yaml

# Wait for cert-manager to be ready
echo "Waiting for cert-manager to be ready..."
kubectl wait --for=condition=Available --timeout=300s deployment/cert-manager -n cert-manager
kubectl wait --for=condition=Available --timeout=300s deployment/cert-manager-webhook -n cert-manager
kubectl wait --for=condition=Available --timeout=300s deployment/cert-manager-cainjector -n cert-manager

# Install AWS Load Balancer Controller
wget https://github.com/kubernetes-sigs/aws-load-balancer-controller/releases/download/v2.6.2/v2_6_2_full.yaml

# Get cluster name from terraform output
CLUSTER_NAME=$(terraform output -raw cluster_name)
LBC_ROLE_ARN=$(terraform output -raw aws_load_balancer_controller_role_arn)

# Replace cluster name in the manifest (macOS compatible)
sed -i '' "s/your-cluster-name/$CLUSTER_NAME/g" v2_6_2_full.yaml

# Apply the manifest
kubectl apply -f v2_6_2_full.yaml

# Create service account with IAM role
kubectl annotate serviceaccount aws-load-balancer-controller \
  -n kube-system \
  eks.amazonaws.com/role-arn=$LBC_ROLE_ARN --overwrite

# Restart the deployment to pick up the new service account annotation
kubectl rollout restart deployment aws-load-balancer-controller -n kube-system

echo "Installing ArgoCD..."
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

# Annotate ArgoCD service account with IAM role
ARGOCD_ROLE_ARN=$(terraform output -raw argocd_role_arn)
kubectl annotate serviceaccount argocd-server \
  -n argocd \
  eks.amazonaws.com/role-arn=$ARGOCD_ROLE_ARN --overwrite

echo "Waiting for ArgoCD to be ready..."
kubectl wait --for=condition=Available --timeout=300s deployment/argocd-server -n argocd

echo "Getting ArgoCD admin password..."
echo "Username: admin"
echo "Initial Password: $(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d)"

echo "To access ArgoCD UI, apply the ingress:"
echo "kubectl apply -f k8s-examples/argocd-ingress.yaml"

echo "Installation complete!"